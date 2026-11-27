package app.gyrogolf.tv

import android.content.Context
import android.media.MediaCodec
import android.media.MediaFormat
import android.os.Build
import android.util.DisplayMetrics
import android.util.Log
import android.view.Surface
import android.view.WindowManager
import app.gyrogolf.common.Advertiser
import app.gyrogolf.common.StreamProtocol
import app.gyrogolf.common.StreamProtocol.CLOCK
import app.gyrogolf.common.StreamProtocol.CONFIG
import app.gyrogolf.common.StreamProtocol.FRAME
import app.gyrogolf.common.StreamProtocol.KEYFRAME
import app.gyrogolf.common.StreamProtocol.NEED_KEY
import app.gyrogolf.common.StreamProtocol.PING
import app.gyrogolf.common.StreamProtocol.PONG
import app.gyrogolf.common.StreamProtocol.STATS
import org.json.JSONObject
import java.io.BufferedInputStream
import java.io.BufferedOutputStream
import java.io.DataInputStream
import java.io.DataOutputStream
import java.net.InetSocketAddress
import java.net.ServerSocket
import java.net.Socket
import java.util.concurrent.LinkedBlockingDeque
import java.util.concurrent.TimeUnit

/**
 * The TV as a plain monitor for a phone that runs and renders the game: accepts the phone's H.264
 * stream (see [StreamProtocol]) and hardware-decodes it straight onto [ScreenActivity]'s surface.
 * Advertised on the LAN as _gyroscreen._tcp so the phone finds the TV by itself.
 */
object ScreenLink {
    private const val TAG = "GyroGolfScreen"

    @Volatile var active = false
        private set
    @Volatile var phoneName = ""
        private set
    /** Status text for the screen activity ("Connecting…", "Phone disconnected…"). */
    var onStatus: ((String?) -> Unit)? = null

    private var serverSocket: ServerSocket? = null
    private var advertiser: Advertiser? = null
    @Volatile private var session: Session? = null
    @Volatile private var surface: Surface? = null
    private var onConnect: (() -> Unit)? = null
    private lateinit var appContext: Context
    private val api by lazy { app.gyrogolf.common.LocalApi(appContext, "GyroGolf TV") }

    fun start(context: Context, onConnect: () -> Unit) {
        appContext = context
        this.onConnect = onConnect
        if (serverSocket != null) return
        val ss = try {
            ServerSocket().apply { reuseAddress = true; bind(InetSocketAddress(StreamProtocol.PORT)) }
        } catch (e: Exception) { Log.w(TAG, "can't listen on ${StreamProtocol.PORT}", e); return }
        serverSocket = ss
        advertiser = Advertiser(context, StreamProtocol.PORT, Advertiser.SCREEN_TYPE, "GyroGolf TV (${Build.MODEL})").also { it.setRoom("") }
        Thread({
            while (!ss.isClosed) {
                val s = try { ss.accept() } catch (e: Exception) { break }
                session?.close("replaced by a new phone")
                session = Session(s).also { it.start() }
            }
        }, "screen-accept").start()
        Log.i(TAG, "waiting for a phone host on ${StreamProtocol.PORT}")
    }

    fun stop() {
        session?.close("TV app closed")
        runCatching { serverSocket?.close() }
        serverSocket = null
        advertiser?.stop()
        advertiser = null
    }

    /** Back on the TV: stop showing the phone (the phone keeps the round and can reconnect). */
    fun disconnect() { session?.close("stopped on the TV") }

    fun attach(s: Surface) { surface = s; session?.surfaceChanged() }
    fun detach() { surface = null; session?.surfaceChanged() }

    private fun tvHello(): JSONObject {
        val wm = appContext.getSystemService(Context.WINDOW_SERVICE) as WindowManager
        val dm = DisplayMetrics()
        @Suppress("DEPRECATION") wm.defaultDisplay.getRealMetrics(dm)
        @Suppress("DEPRECATION") val hz = wm.defaultDisplay.refreshRate
        return JSONObject().put("name", "${Build.MANUFACTURER} ${Build.MODEL}")
            .put("w", maxOf(dm.widthPixels, dm.heightPixels)).put("h", minOf(dm.widthPixels, dm.heightPixels))
            .put("densityDpi", dm.densityDpi).put("hz", hz.toDouble()).put("sdk", Build.VERSION.SDK_INT)
    }

    private class Session(private val socket: Socket) {
        private val queue = LinkedBlockingDeque<StreamProtocol.Packet>()
        private lateinit var out: DataOutputStream
        @Volatile private var open = true
        @Volatile private var codec: MediaCodec? = null
        @Volatile private var codecSurface: Surface? = null
        private var config: StreamProtocol.Packet? = null
        @Volatile private var skipping = false
        @Volatile private var offsetUs = 0L // TV clock - phone clock
        @Volatile private var hasOffset = false
        private var w = 1920
        private var h = 1080
        // stats
        @Volatile private var frames = 0
        @Volatile private var bytes = 0L
        @Volatile private var drops = 0
        private val latencies = ArrayList<Long>()
        private val decodeMs = ArrayList<Long>()
        private val inTimes = HashMap<Long, Long>()

        fun start() = Thread({ run() }, "screen-read").start()

        private fun run() {
            try {
                socket.tcpNoDelay = true
                socket.receiveBufferSize = 1 shl 20
                val inp = DataInputStream(BufferedInputStream(socket.getInputStream(), 1 shl 16))
                out = DataOutputStream(BufferedOutputStream(socket.getOutputStream()))
                val hello = JSONObject(StreamProtocol.readHello(inp))
                w = hello.optInt("w", 1920); h = hello.optInt("h", 1080)
                phoneName = hello.optString("name", "phone")
                synchronized(this) { StreamProtocol.writeHello(out, tvHello().toString()) }
                Log.i(TAG, "phone host connected: $phoneName ${w}x$h from ${socket.inetAddress.hostAddress}")
                active = true
                onStatus?.invoke("Connecting to $phoneName…")
                onConnect?.invoke()
                Thread({ decodeLoop() }, "screen-decode").start()
                Thread({ statsLoop() }, "screen-stats").start()
                while (open) {
                    val p = StreamProtocol.read(inp)
                    when (p.type) {
                        PING -> reply(PONG, p.timeUs, JSONObject().put("tvUs", StreamProtocol.nowUs()).toString().toByteArray())
                        CLOCK -> { offsetUs = JSONObject(p.data.decodeToString()).optLong("offsetUs"); hasOffset = true }
                        CONFIG -> { config = p; queue.clear(); skipping = false; queue.add(p) }
                        KEYFRAME -> { if (skipping) { queue.clear(); config?.let { queue.add(it) } }; skipping = false; queue.add(p); bytes += p.data.size }
                        FRAME -> {
                            bytes += p.data.size
                            // Falling behind (> ~170 ms of frames waiting at 30 fps): jump to the next key frame
                            // instead of showing an ever-later picture.
                            if (!skipping && queue.size > 5) { skipping = true; drops += queue.size; queue.clear(); reply(NEED_KEY, 0, ByteArray(0)) }
                            if (skipping) drops++ else queue.add(p)
                        }
                        // A phone host asks for the courses imported on this TV (one shared library).
                        StreamProtocol.COURSE_LIST_REQ -> Thread {
                            val arr = org.json.JSONArray(); api.savedMetas().forEach { arr.put(it) }
                            reply(StreamProtocol.COURSE_LIST, 0, arr.toString().toByteArray())
                        }.start()
                        StreamProtocol.COURSE_REQ -> Thread {
                            val id = p.data.decodeToString()
                            val json = api.savedCourse(id) ?: return@Thread
                            val meta = api.savedMetas().firstOrNull { it.optString("id") == id } ?: return@Thread
                            reply(StreamProtocol.COURSE, 0, JSONObject().put("id", id).put("meta", meta).put("json", json).toString().toByteArray())
                        }.start()
                        StreamProtocol.BYE -> break
                    }
                }
            } catch (e: Exception) {
                if (open) Log.i(TAG, "stream ended: ${e.message}")
            }
            close("phone disconnected")
        }

        private fun reply(type: Int, t: Long, data: ByteArray) {
            try { synchronized(this) { StreamProtocol.write(out, type, t, data); out.flush() } } catch (_: Exception) {}
        }

        fun surfaceChanged() { queue.offerFirst(StreamProtocol.Packet(-1, 0, ByteArray(0))) } // wake the decoder

        private fun openCodec(s: Surface): MediaCodec {
            val fmt = MediaFormat.createVideoFormat(MediaFormat.MIMETYPE_VIDEO_AVC, w, h)
            if (Build.VERSION.SDK_INT >= 30) fmt.setInteger(MediaFormat.KEY_LOW_LATENCY, 1)
            fmt.setInteger(MediaFormat.KEY_PRIORITY, 0)
            val c = MediaCodec.createDecoderByType(MediaFormat.MIMETYPE_VIDEO_AVC)
            c.configure(fmt, s, null, 0)
            c.start()
            codecSurface = s
            Log.i(TAG, "decoder ${c.name} ${w}x$h")
            return c
        }

        private fun releaseCodec() {
            codec?.let { runCatching { it.stop() }; runCatching { it.release() } }
            codec = null; codecSurface = null
        }

        private fun decodeLoop() {
            val info = MediaCodec.BufferInfo()
            var shown = false
            var needConfig = true
            var waitKey = true
            while (open) {
                val s = surface
                if (s == null || (codec != null && codecSurface !== s)) { releaseCodec(); needConfig = true }
                if (s != null && codec == null) {
                    try { codec = openCodec(s) } catch (e: Exception) { Log.w(TAG, "decoder failed", e); Thread.sleep(500); continue }
                    needConfig = true
                    reply(NEED_KEY, 0, ByteArray(0))
                }
                val p = queue.poll(4, TimeUnit.MILLISECONDS)
                val c = codec
                if (p != null && p.type >= 0 && c != null) {
                    // A new decoder needs the codec config, then a key frame, before anything else.
                    if (needConfig && p.type != CONFIG) { config?.let { feed(c, it) }; needConfig = false; waitKey = true }
                    when (p.type) {
                        CONFIG -> { needConfig = false; waitKey = true; feed(c, p) }
                        KEYFRAME -> { waitKey = false; feed(c, p) }
                        else -> if (waitKey) drops++ else feed(c, p)
                    }
                }
                if (c != null) {
                    while (true) {
                        val idx = try { c.dequeueOutputBuffer(info, 0) } catch (e: Exception) { -1 }
                        if (idx < 0) break
                        val now = StreamProtocol.nowUs()
                        c.releaseOutputBuffer(idx, true)
                        frames++
                        inTimes.remove(info.presentationTimeUs)?.let { synchronized(decodeMs) { decodeMs.add((now - it) / 1000) } }
                        if (hasOffset) synchronized(latencies) { latencies.add((now - offsetUs - info.presentationTimeUs) / 1000) }
                        if (!shown) { shown = true; onStatus?.invoke(null) }
                    }
                }
            }
            releaseCodec()
        }

        private fun feed(c: MediaCodec, p: StreamProtocol.Packet) {
            val idx = try { c.dequeueInputBuffer(30_000) } catch (e: Exception) { -1 }
            if (idx < 0) { drops++; return }
            val buf = c.getInputBuffer(idx) ?: return
            buf.clear()
            if (p.data.size > buf.capacity()) { c.queueInputBuffer(idx, 0, 0, 0, 0); drops++; return }
            buf.put(p.data)
            val flags = when (p.type) { CONFIG -> MediaCodec.BUFFER_FLAG_CODEC_CONFIG; KEYFRAME -> MediaCodec.BUFFER_FLAG_KEY_FRAME; else -> 0 }
            if (p.type != CONFIG) { if (inTimes.size > 240) inTimes.clear(); inTimes[p.timeUs] = StreamProtocol.nowUs() }
            c.queueInputBuffer(idx, 0, p.data.size, p.timeUs, flags)
        }

        private fun statsLoop() {
            var last = System.nanoTime()
            while (open) {
                Thread.sleep(2000)
                val now = System.nanoTime()
                val sec = (now - last) / 1e9; last = now
                fun med(l: ArrayList<Long>): Long = synchronized(l) { val v = l.sorted(); l.clear(); if (v.isEmpty()) -1 else v[v.size / 2] }
                fun p95(l: ArrayList<Long>): Long = synchronized(l) { val v = l.sorted(); if (v.isEmpty()) -1 else v[(v.size * 95) / 100] }
                val latP95 = p95(latencies)
                val o = JSONObject()
                    .put("fps", Math.round(frames / sec)).put("kbps", Math.round(bytes * 8 / 1000 / sec))
                    .put("decodeMs", med(decodeMs)).put("latencyMs", med(latencies)).put("latencyP95Ms", latP95)
                    .put("drops", drops).put("queue", queue.size).put("w", w).put("h", h)
                frames = 0; bytes = 0; drops = 0
                reply(STATS, StreamProtocol.nowUs(), o.toString().toByteArray())
                Log.i("GyroGolfPerf", JSONObject().put("screen", o).put("phone", phoneName).toString())
            }
        }

        fun close(why: String) {
            if (!open) return
            open = false
            Log.i(TAG, "screen session closed: $why")
            runCatching { synchronized(this) { StreamProtocol.write(out, StreamProtocol.BYE, 0, ByteArray(0)); out.flush() } }
            runCatching { socket.close() }
            queue.offer(StreamProtocol.Packet(-1, 0, ByteArray(0)))
            if (session === this) { session = null; active = false; onStatus?.invoke("Phone disconnected ($why)") }
        }
    }
}
