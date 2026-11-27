package app.gyrogolf.phone

import android.app.Presentation
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.hardware.display.DisplayManager
import android.hardware.display.VirtualDisplay
import android.media.MediaCodec
import android.media.MediaCodecInfo
import android.media.MediaFormat
import android.net.wifi.WifiManager
import android.os.BatteryManager
import android.os.Build
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.os.PowerManager
import android.util.Log
import android.view.Display
import android.view.Surface
import android.webkit.WebView
import app.gyrogolf.common.Advertiser
import app.gyrogolf.common.GameBridge
import app.gyrogolf.common.GameHost
import app.gyrogolf.common.GameServer
import app.gyrogolf.common.GameWebView
import app.gyrogolf.common.LocalApi
import app.gyrogolf.common.StreamProtocol
import org.json.JSONObject

/**
 * The phone as the game console: it runs the whole game (the same game page the TV app runs) and
 * renders it on a private off-screen display at the TV's resolution. That display's pixels go straight
 * into the hardware H.264 encoder (no copies), and [StreamSender] sends the video to the TV app, which
 * only decodes it. The phone's own screen keeps the controller UI; other phones join this phone.
 */
class HostSession(private val activity: MainActivity) : GameHost {
    override val context: Context get() = activity
    override val versionName: String get() = BuildConfig.VERSION_NAME

    private val main = Handler(Looper.getMainLooper())
    @Volatile var running = false
        private set
    private var tvName = ""
    private var sender: StreamSender? = null
    private var encoder: MediaCodec? = null
    private var inputSurface: Surface? = null
    private var display: VirtualDisplay? = null
    private var presentation: Presentation? = null
    private var web: WebView? = null
    private var server: GameServer? = null
    private var advertiser: Advertiser? = null
    private var api: LocalApi? = null
    private var bridge: GameBridge? = null
    private var wifiLock: WifiManager.WifiLock? = null
    private var thermalListener: Any? = null
    @Volatile private var thermal = 0
    private var width = 1920
    private var height = 1080
    private var dpi = 320
    private var encodedFrames = 0L
    private var encodeLatency = ArrayList<Long>()
    private var lastStatsAt = 0L
    private var room = ""
    private var codecName = ""
    @Volatile private var skippedFast = 0L
    private var bitrate = START_BITRATE
    private var calmTicks = 0
    private var slowTicks = 0

    /** Connect to the TV (background thread), then build the pipeline on the main thread. */
    fun start(host: String, port: Int) {
        if (running) stop("restarting")
        running = true
        status("connecting", "Connecting to the TV at $host…")
        Thread({
            val hello = JSONObject().put("name", "${Build.MANUFACTURER} ${Build.MODEL}").put("w", 1920).put("h", 1080).put("fps", 60)
            val s = StreamSender(host, port, hello,
                onTvHello = { tv -> tvName = tv.optString("name", "TV") },
                onNeedKey = { requestKeyFrame() },
                onState = { st -> if (running) status(st, if (st == "streaming") "On $tvName" else "Lost the TV — reconnecting…") },
                onPacket = { p -> onTvPacket(p) })
            val tv = try { s.connectFirst() } catch (e: Exception) {
                Log.w(TAG, "can't reach the TV", e)
                main.post { running = false; status("failed", "Couldn't reach the TV at $host:$port. Is the GyroGolf TV app open on it?") }
                return@Thread
            }
            sender = s
            main.post { if (running) buildPipeline(tv) else s.close() }
        }, "host-connect").start()
    }

    private fun buildPipeline(tv: JSONObject) {
        try {
            // Stream at the TV's resolution (1080p for a 4K TV running a 1080p UI), at its UI density so
            // the HUD and lobby are laid out exactly as on the TV app.
            val tvW = tv.optInt("w", 1920); val tvH = tv.optInt("h", 1080)
            val scale = minOf(1.0, 1920.0 / tvW)
            width = (tvW * scale).toInt() and -2
            height = (tvH * scale).toInt() and -2
            dpi = (tv.optInt("densityDpi", 320) * scale).toInt().coerceIn(120, 640)
            startEncoder()
            val dm = activity.getSystemService(DisplayManager::class.java)
            display = try {
                dm.createVirtualDisplay("GyroGolf on TV", width, height, dpi, inputSurface, DisplayManager.VIRTUAL_DISPLAY_FLAG_PRESENTATION)
            } catch (e: SecurityException) {
                dm.createVirtualDisplay("GyroGolf on TV", width, height, dpi, inputSurface, 0)
            }
            startGame(display!!.display)
            acquireWifi()
            watchThermal()
            main.postDelayed(statsTick, 2000)
            Log.i(TAG, "hosting on $tvName: ${width}x$height @${dpi}dpi, encoder $codecName")
        } catch (e: Exception) {
            Log.e(TAG, "host pipeline failed", e)
            stop("Couldn't start hosting: ${e.message}")
        }
    }

    // ---------------- encoder ----------------
    private fun startEncoder() {
        val fmt = MediaFormat.createVideoFormat(MediaFormat.MIMETYPE_VIDEO_AVC, width, height).apply {
            setInteger(MediaFormat.KEY_COLOR_FORMAT, MediaCodecInfo.CodecCapabilities.COLOR_FormatSurface)
            setInteger(MediaFormat.KEY_BIT_RATE, bitrate)
            // Constant bitrate: predictable for the Wi-Fi link; adapted every 2 s (adaptBitrate).
            setInteger(MediaFormat.KEY_BITRATE_MODE, MediaCodecInfo.EncoderCapabilities.BITRATE_MODE_CBR)
            setInteger(MediaFormat.KEY_FRAME_RATE, STREAM_FPS)
            // The virtual display composes at the phone's refresh rate (90–120 Hz on a Pixel): without
            // this cap the encoder produced 90–120 fps, far more than the link could carry.
            if (Build.VERSION.SDK_INT >= 29) setFloat(MediaFormat.KEY_MAX_FPS_TO_ENCODER, STREAM_FPS.toFloat())
            setInteger(MediaFormat.KEY_I_FRAME_INTERVAL, 1)
            // A still picture still produces frames (~10 fps), so the TV is never left on a stale frame.
            setLong(MediaFormat.KEY_REPEAT_PREVIOUS_FRAME_AFTER, 100_000)
            setInteger(MediaFormat.KEY_PRIORITY, 0) // realtime
            if (Build.VERSION.SDK_INT >= 30) setInteger(MediaFormat.KEY_LATENCY, 1)
            setInteger(MediaFormat.KEY_PROFILE, MediaCodecInfo.CodecProfileLevel.AVCProfileHigh)
            setInteger(MediaFormat.KEY_LEVEL, MediaCodecInfo.CodecProfileLevel.AVCLevel4)
        }
        val enc = MediaCodec.createEncoderByType(MediaFormat.MIMETYPE_VIDEO_AVC)
        try { enc.configure(fmt, null, null, MediaCodec.CONFIGURE_FLAG_ENCODE) }
        catch (e: Exception) {
            // Some encoders reject the profile/level hints: fall back to their defaults.
            Log.w(TAG, "encoder rejected High profile, using defaults", e)
            fmt.removeKey(MediaFormat.KEY_PROFILE); fmt.removeKey(MediaFormat.KEY_LEVEL)
            enc.reset(); enc.configure(fmt, null, null, MediaCodec.CONFIGURE_FLAG_ENCODE)
        }
        codecName = enc.name
        inputSurface = enc.createInputSurface()
        enc.start()
        encoder = enc
        Thread({ drain(enc) }, "host-encode").apply { priority = Thread.MAX_PRIORITY }.start()
    }

    private fun drain(enc: MediaCodec) {
        try { drainLoop(enc) } catch (t: Throwable) {
            // Never take the whole app (and the player's controller) down because of the stream.
            Log.e(TAG, "encoder thread failed", t)
            main.post { if (running) stop("The TV stream stopped (${t.javaClass.simpleName}). Play on the TV instead, or start again.") }
        }
    }

    private fun drainLoop(enc: MediaCodec) {
        val info = MediaCodec.BufferInfo()
        var lastSentUs = 0L
        while (running && encoder === enc) {
            val idx = try { enc.dequeueOutputBuffer(info, 20_000) } catch (e: Exception) { break }
            if (idx < 0) continue
            val buf = enc.getOutputBuffer(idx)
            if (buf != null && info.size > 0) {
                val data = ByteArray(info.size)
                buf.position(info.offset); buf.get(data, 0, info.size)
                val type = when {
                    info.flags and MediaCodec.BUFFER_FLAG_CODEC_CONFIG != 0 -> StreamProtocol.CONFIG
                    info.flags and MediaCodec.BUFFER_FLAG_KEY_FRAME != 0 -> StreamProtocol.KEYFRAME
                    else -> StreamProtocol.FRAME
                }
                // Frames closer together than the stream rate (an encoder ignoring the fps cap). Counted
                // only: dropping a P-frame would corrupt the picture; the game itself renders at 30 fps.
                if (type == StreamProtocol.FRAME && info.presentationTimeUs - lastSentUs < 1_000_000L / STREAM_FPS - 4_000) skippedFast++
                if (type != StreamProtocol.CONFIG) lastSentUs = info.presentationTimeUs
                if (type != StreamProtocol.CONFIG) {
                    encodedFrames++
                    // Frame timestamps are the display's composition time (System.nanoTime base).
                    synchronized(encodeLatency) { if (encodeLatency.size < 600) encodeLatency.add((StreamProtocol.nowUs() - info.presentationTimeUs) / 1000) }
                }
                sender?.sendVideo(type, info.presentationTimeUs, data)
            }
            runCatching { enc.releaseOutputBuffer(idx, false) }
        }
    }

    private fun requestKeyFrame() {
        runCatching { encoder?.setParameters(Bundle().apply { putInt(MediaCodec.PARAMETER_KEY_REQUEST_SYNC_FRAME, 0) }) }
    }

    // ---------------- the game ----------------
    private fun startGame(d: Display) {
        val a = LocalApi(activity, "GyroGolf/${BuildConfig.VERSION_NAME} (phone-hosted golf game)")
        val srv = GameServer { name, args -> gameHook(name, *args) }
        srv.startOnFreePort()
        val adv = Advertiser(activity, srv.port, Advertiser.SERVICE_TYPE, "GyroGolf (${Build.MODEL})")
        api = a; server = srv; advertiser = adv
        bridge = GameBridge(this, srv, adv, a)
        val p = object : Presentation(activity, d) {
            override fun onCreate(savedInstanceState: Bundle?) {
                super.onCreate(savedInstanceState)
                setCancelable(false)
                setContentView(createWeb(context))
            }
        }
        presentation = p
        p.show()
    }

    private fun createWeb(ctx: Context): WebView {
        val w = GameWebView.create(ctx, api!!, bridge!!, "display/index.html?host=phone") { gone ->
            (gone.parent as? android.view.ViewGroup)?.removeView(gone)
            gone.destroy()
            if (running) presentation?.setContentView(createWeb(ctx))
        }
        web = w
        return w
    }

    /** Courses imported on the TV are copied to this phone, so both have the same library. */
    private fun onTvPacket(p: StreamProtocol.Packet) {
        when (p.type) {
            StreamProtocol.COURSE_LIST -> {
                val list = runCatching { org.json.JSONArray(p.data.decodeToString()) }.getOrNull() ?: return
                // The pipeline (and its LocalApi) may still be starting: wait for it briefly.
                Thread {
                    var tries = 0
                    while (api == null && running && tries++ < 50) Thread.sleep(100)
                    val a = api ?: return@Thread
                    for (i in 0 until list.length()) {
                        val id = list.optJSONObject(i)?.optString("id") ?: continue
                        if (!a.hasCourse(id)) sender?.request(StreamProtocol.COURSE_REQ, id.toByteArray())
                    }
                }.start()
            }
            StreamProtocol.COURSE -> {
                val o = runCatching { JSONObject(p.data.decodeToString()) }.getOrNull() ?: return
                val r = api?.saveCourse(o.getString("id"), o.getString("json"), o.getJSONObject("meta").toString())
                Log.i(TAG, "course from the TV: ${o.optString("id")} -> $r")
                if (r == "ok") gameHook("onCoursesChanged")
            }
        }
    }

    fun gameHook(name: String, vararg args: Any) {
        val code = GameWebView.hookJs(name, args)
        main.post { web?.evaluateJavascript(code, null) }
    }

    override fun onRoom(code: String) {
        room = code
        // Our own controller joins our own game over the loopback.
        val o = JSONObject().put("host", "127.0.0.1").put("port", server?.port ?: 8765).put("room", code).put("tv", tvName)
        activity.callHook("onHostRoom", o.toString())
    }

    override fun deviceExtras(o: JSONObject) {
        o.put("role", "phone-host").put("thermal", thermal)
    }

    override fun perfExtras(o: JSONObject) {
        o.put("host", hostStats(false))
    }

    override fun exit() { main.post { stop("Stopped hosting") } }

    // ---------------- thermals, battery, Wi-Fi ----------------
    private fun watchThermal() {
        if (Build.VERSION.SDK_INT < 29) return
        val pm = activity.getSystemService(PowerManager::class.java)
        val l = PowerManager.OnThermalStatusChangedListener { st ->
            thermal = st
            Log.i(TAG, "thermal status $st")
            gameHook("onThermal", st)
        }
        pm.addThermalStatusListener(activity.mainExecutor, l)
        thermalListener = l
        thermal = pm.currentThermalStatus
    }

    private fun battery(): JSONObject {
        val i = activity.registerReceiver(null, IntentFilter(Intent.ACTION_BATTERY_CHANGED))
        val level = i?.getIntExtra(BatteryManager.EXTRA_LEVEL, -1) ?: -1
        val scale = i?.getIntExtra(BatteryManager.EXTRA_SCALE, 100) ?: 100
        val plugged = (i?.getIntExtra(BatteryManager.EXTRA_PLUGGED, 0) ?: 0) != 0
        val temp = (i?.getIntExtra(BatteryManager.EXTRA_TEMPERATURE, 0) ?: 0) / 10.0
        return JSONObject().put("pct", if (level >= 0) level * 100 / maxOf(1, scale) else -1).put("charging", plugged).put("tempC", temp)
    }

    private fun acquireWifi() {
        val wm = activity.applicationContext.getSystemService(Context.WIFI_SERVICE) as WifiManager
        @Suppress("DEPRECATION")
        val mode = if (Build.VERSION.SDK_INT >= 29) WifiManager.WIFI_MODE_FULL_LOW_LATENCY else WifiManager.WIFI_MODE_FULL_HIGH_PERF
        wifiLock = wm.createWifiLock(mode, "gyrogolf-stream").apply { setReferenceCounted(false); acquire() }
    }

    private fun hostStats(reset: Boolean): JSONObject {
        val now = System.nanoTime()
        val sec = if (lastStatsAt == 0L) 2.0 else maxOf(0.5, (now - lastStatsAt) / 1e9)
        val o = JSONObject().put("tv", tvName).put("w", width).put("h", height).put("encoder", codecName)
            .put("thermal", thermal).put("battery", battery())
        if (Build.VERSION.SDK_INT >= 30) {
            val pm = activity.getSystemService(PowerManager::class.java)
            val head = pm.getThermalHeadroom(10)
            if (!head.isNaN()) o.put("headroom", Math.round(head * 100) / 100.0)
        }
        if (reset) {
            lastStatsAt = now
            o.put("encFps", Math.round(encodedFrames / sec)); encodedFrames = 0
            synchronized(encodeLatency) { val v = encodeLatency.sorted(); encodeLatency.clear(); o.put("encodeMs", if (v.isEmpty()) -1 else v[v.size / 2]) }
            sender?.let { s -> o.put("link", s.takeStats(sec)); s.tvStats?.let { o.put("tvScreen", it) } }
        }
        return o
    }

    private val statsTick = object : Runnable {
        override fun run() {
            if (!running) return
            val o = hostStats(true).put("state", if (sender?.isConnected == true) "streaming" else "reconnecting")
            adaptBitrate(o)
            activity.callHook("onHostStats", o.toString())
            Log.i("GyroGolfPerf", JSONObject().put("host", o).toString())
            main.postDelayed(this, 2000)
        }
    }

    /** Lower the bitrate fast when the link falls behind, raise it slowly while it keeps up. */
    private fun adaptBitrate(o: JSONObject) {
        val s = sender ?: return
        val congested = s.takeCongestion() > 0
        val old = bitrate
        if (congested) { bitrate = maxOf(MIN_BITRATE, (bitrate * 0.7).toInt()); calmTicks = 0; slowTicks++ }
        else { slowTicks = 0; if (++calmTicks >= 5) { calmTicks = 0; bitrate = minOf(MAX_BITRATE, (bitrate * 1.15).toInt()) } }
        if (bitrate != old) runCatching { encoder?.setParameters(Bundle().apply { putInt(MediaCodec.PARAMETER_KEY_VIDEO_BITRATE, bitrate) }) }
        o.put("bitrateKbps", bitrate / 1000).put("overRateFrames", skippedFast)
        // Still falling behind at the lowest bitrate: tell the player instead of showing a frozen TV.
        if (slowTicks >= 3 && bitrate == MIN_BITRATE) o.put("slowLink", true)
    }

    private fun status(state: String, text: String) {
        activity.callHook("onHostState", JSONObject().put("state", state).put("text", text).put("tv", tvName).toString())
    }

    /** Toggle the latency-test clock on the TV picture. */
    fun latencyTest(on: Boolean) = gameHook("onLatencyTest", on)

    fun stop(why: String = "Stopped hosting") {
        val was = running
        running = false
        main.removeCallbacks(statsTick)
        runCatching { presentation?.dismiss() }
        presentation = null
        web?.let { runCatching { it.destroy() } }
        web = null
        advertiser?.stop(); advertiser = null
        server?.shutdown(); server = null
        display?.release(); display = null
        encoder?.let { e -> runCatching { e.signalEndOfInputStream() }; runCatching { e.stop() }; runCatching { e.release() } }
        encoder = null
        inputSurface?.release(); inputSurface = null
        sender?.close(); sender = null
        wifiLock?.let { runCatching { it.release() } }; wifiLock = null
        if (Build.VERSION.SDK_INT >= 29) (thermalListener as? PowerManager.OnThermalStatusChangedListener)?.let {
            activity.getSystemService(PowerManager::class.java).removeThermalStatusListener(it)
        }
        thermalListener = null
        if (was) status("stopped", why)
    }

    companion object {
        private const val TAG = "GyroGolfHost"
        const val STREAM_FPS = 30
        // Build 8's link to the TV carried ~6–15 Mbps: start at 8, adapt between 3 and 16.
        const val START_BITRATE = 8_000_000
        const val MIN_BITRATE = 3_000_000
        const val MAX_BITRATE = 16_000_000
    }
}
