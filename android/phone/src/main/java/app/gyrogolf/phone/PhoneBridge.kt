package app.gyrogolf.phone

import android.content.Context
import android.hardware.Sensor
import android.hardware.SensorEvent
import android.hardware.SensorEventListener
import android.hardware.SensorManager
import android.net.nsd.NsdManager
import android.net.nsd.NsdServiceInfo
import android.net.wifi.WifiManager
import android.os.Build
import android.os.Handler
import android.os.HandlerThread
import android.os.VibrationEffect
import android.os.Vibrator
import android.os.VibratorManager
import android.util.Log
import android.webkit.JavascriptInterface
import org.java_websocket.client.WebSocketClient
import org.java_websocket.handshake.ServerHandshake
import org.json.JSONObject
import java.net.URI
import java.util.concurrent.ConcurrentLinkedQueue

/** window.GyroNative in the controller page. */
class PhoneBridge(private val activity: MainActivity) {
    // ---------------- WebSocket to the TV ----------------
    @Volatile private var current: WebSocketClient? = null

    @JavascriptInterface
    fun connect(url: String) {
        current?.let { runCatching { it.closeBlocking() } }
        val s = object : WebSocketClient(URI(url)) {
            override fun onOpen(h: ServerHandshake) {
                if (current === this) activity.callHook("onOpen")
            }
            override fun onMessage(message: String) {
                if (current === this) activity.callHook("onMessage", message)
            }
            override fun onClose(code: Int, reason: String?, remote: Boolean) {
                if (current === this) activity.callHook("onClose")
            }
            override fun onError(ex: Exception) { Log.w(TAG, "ws error", ex) }
        }
        s.connectionLostTimeout = 10
        s.isTcpNoDelay = true
        current = s
        s.connect()
    }

    @JavascriptInterface
    fun send(text: String) {
        current?.let { if (it.isOpen) it.send(text) }
    }

    @JavascriptInterface
    fun disconnect() {
        val s = current
        current = null
        s?.close()
    }

    // ---------------- Gyroscope (~200 Hz) ----------------
    private val sensors = activity.getSystemService(Context.SENSOR_SERVICE) as SensorManager
    private val gyro: Sensor? = sensors.getDefaultSensor(Sensor.TYPE_GYROSCOPE)
    // Highest normal priority so rendering the game on this phone (when hosting) never delays samples.
    private val sensorThread = HandlerThread("gyro", android.os.Process.THREAD_PRIORITY_URGENT_DISPLAY).apply { start() }
    private val sensorHandler = Handler(sensorThread.looper)
    private val pending = ConcurrentLinkedQueue<DoubleArray>()
    @Volatile private var baseNs = 0L
    @Volatile private var gyroWanted = false
    @Volatile private var gyroOn = false
    @Volatile private var measuredHz = 0.0
    private var rateCount = 0
    private var rateStart = 0L

    private val listener = object : SensorEventListener {
        override fun onSensorChanged(e: SensorEvent) {
            // Android's device frame matches the W3C one the detector expects: x right, y up, z out of screen; rad/s.
            if (baseNs == 0L) baseNs = e.timestamp
            val tMs = (e.timestamp - baseNs) / 1_000_000.0 // ms since the gyro started, monotonic
            pending.add(doubleArrayOf(tMs, e.values[0].toDouble(), e.values[1].toDouble(), e.values[2].toDouble()))
            rateCount++
            if (rateStart == 0L) rateStart = e.timestamp
            if (e.timestamp - rateStart > 2_000_000_000L) {
                measuredHz = rateCount * 1e9 / (e.timestamp - rateStart)
                rateCount = 0; rateStart = e.timestamp
            }
        }
        override fun onAccuracyChanged(sensor: Sensor?, accuracy: Int) {}
    }

    // Deliver batches to the page every ~16 ms; each sample keeps its own timestamp.
    private val flusher = object : Runnable {
        override fun run() {
            if (!gyroOn) return
            if (pending.isNotEmpty()) {
                val sb = StringBuilder("window.__ggNative&&window.__ggNative.onGyro&&window.__ggNative.onGyro([")
                var first = true
                while (true) {
                    val s = pending.poll() ?: break
                    if (!first) sb.append(',')
                    first = false
                    sb.append(s[0]).append(',').append(s[1]).append(',').append(s[2]).append(',').append(s[3])
                }
                sb.append("])")
                activity.js(sb.toString())
            }
            sensorHandler.postDelayed(this, 16)
        }
    }

    @JavascriptInterface
    fun startGyro(): Boolean {
        if (gyro == null) return false
        gyroWanted = true
        registerGyro()
        return true
    }

    @JavascriptInterface
    fun stopGyro() {
        gyroWanted = false
        unregisterGyro()
    }

    @JavascriptInterface
    fun gyroInfo(): String {
        val g = gyro ?: return "none"
        val hz = if (measuredHz > 0) "%.0f Hz".format(measuredHz) else "${1_000_000 / maxOf(1, g.minDelay)} Hz max"
        return "${g.name}, $hz"
    }

    private fun registerGyro() {
        if (gyroOn || gyro == null) return
        gyroOn = true
        // 5 000 µs = 200 Hz, the most Android 12+ allows without the HIGH_SAMPLING_RATE_SENSORS permission.
        sensors.registerListener(listener, gyro, 5_000, sensorHandler)
        sensorHandler.post(flusher)
    }

    private fun unregisterGyro() {
        if (!gyroOn) return
        gyroOn = false
        sensors.unregisterListener(listener)
        pending.clear()
    }

    fun resume() { if (gyroWanted) registerGyro() }
    fun pause() { unregisterGyro() }

    // ---------------- Vibration ----------------
    private val vibrator: Vibrator? = if (Build.VERSION.SDK_INT >= 31) {
        (activity.getSystemService(Context.VIBRATOR_MANAGER_SERVICE) as VibratorManager).defaultVibrator
    } else {
        @Suppress("DEPRECATION") activity.getSystemService(Context.VIBRATOR_SERVICE) as Vibrator
    }

    @JavascriptInterface
    fun vibrate(ms: Int) {
        vibrator?.vibrate(VibrationEffect.createOneShot(ms.coerceIn(1, 500).toLong(), VibrationEffect.DEFAULT_AMPLITUDE))
    }

    // ---------------- QR, deep links, version ----------------
    @JavascriptInterface
    fun scanQr() = activity.scanQr()

    @JavascriptInterface
    fun initialLink(): String = activity.pendingLink.also { activity.pendingLink = null } ?: ""

    @JavascriptInterface
    fun appVersion(): String = BuildConfig.VERSION_NAME

    // Controller settings + calibration, also kept natively: WebView storage can lose a late write
    // when the app is killed (an update asked for calibration again in build 8).
    private val store = activity.getSharedPreferences("gyrogolf", Context.MODE_PRIVATE)

    @JavascriptInterface
    fun savePrefs(json: String) { store.edit().putString("prefs", json).commit() }

    @JavascriptInterface
    fun loadPrefs(): String = store.getString("prefs", "") ?: ""

    @JavascriptInterface
    fun deviceName(): String = "${Build.MANUFACTURER} ${Build.MODEL}"

    /**
     * Save a swing recording (JSON) to the app's external files dir — pull with
     * adb pull /sdcard/Android/data/app.gyrogolf.phone/files/recordings/ — and open the share sheet.
     */
    @JavascriptInterface
    fun saveRecording(name: String, json: String): String {
        if (!Regex("^[A-Za-z0-9._-]{1,120}$").matches(name)) return ""
        val dir = java.io.File(activity.getExternalFilesDir(null), "recordings").apply { mkdirs() }
        val f = java.io.File(dir, name)
        f.writeText(json)
        activity.runOnUiThread {
            try {
                val uri = androidx.core.content.FileProvider.getUriForFile(activity, "${activity.packageName}.files", f)
                val send = android.content.Intent(android.content.Intent.ACTION_SEND)
                    .setType("application/json")
                    .putExtra(android.content.Intent.EXTRA_STREAM, uri)
                    .putExtra(android.content.Intent.EXTRA_SUBJECT, "GyroGolf swing recording $name")
                    .addFlags(android.content.Intent.FLAG_GRANT_READ_URI_PERMISSION)
                activity.startActivity(android.content.Intent.createChooser(send, "Share swing recording"))
            } catch (e: Exception) { Log.w(TAG, "share failed", e) }
        }
        return "Android/data/${activity.packageName}/files/recordings/$name"
    }

    // ---------------- Hosting the game on this phone (TV = screen only) ----------------
    private val screens = NsdBrowser(activity, app.gyrogolf.common.Advertiser.SCREEN_TYPE, "onScreenFound")

    /** Look for TVs running the GyroGolf TV app (they advertise _gyroscreen._tcp). */
    @JavascriptInterface
    fun findScreens() = screens.start()

    @JavascriptInterface
    fun stopFindScreens() = screens.stop()

    /** Run the game here and show it on the TV at host:port (the TV app's screen port, 8766). */
    @JavascriptInterface
    fun startHost(host: String, port: Int) = activity.runOnUiThread { activity.host.start(host, port) }

    @JavascriptInterface
    fun stopHost() = activity.runOnUiThread { activity.host.stop() }

    @JavascriptInterface
    fun isHosting(): Boolean = activity.host.running

    @JavascriptInterface
    fun latencyTest(on: Boolean) = activity.host.latencyTest(on)

    // ---------------- LAN discovery of TVs ----------------
    private val nsd = activity.getSystemService(Context.NSD_SERVICE) as NsdManager
    private var discovery: NsdManager.DiscoveryListener? = null
    private var multicast: WifiManager.MulticastLock? = null
    private val resolveQueue = ArrayDeque<NsdServiceInfo>()
    private var resolving = false

    @JavascriptInterface
    fun startDiscovery() = activity.runOnUiThread {
        if (discovery != null) return@runOnUiThread
        val wifi = activity.applicationContext.getSystemService(Context.WIFI_SERVICE) as WifiManager
        multicast = wifi.createMulticastLock("gyrogolf").apply { setReferenceCounted(false); acquire() }
        val l = object : NsdManager.DiscoveryListener {
            override fun onServiceFound(info: NsdServiceInfo) {
                activity.runOnUiThread { resolveQueue.addLast(info); resolveNext() }
            }
            override fun onServiceLost(info: NsdServiceInfo) {}
            override fun onDiscoveryStarted(type: String) {}
            override fun onDiscoveryStopped(type: String) {}
            override fun onStartDiscoveryFailed(type: String, code: Int) { Log.w(TAG, "discovery failed $code") }
            override fun onStopDiscoveryFailed(type: String, code: Int) {}
        }
        discovery = l
        try { nsd.discoverServices(SERVICE_TYPE, NsdManager.PROTOCOL_DNS_SD, l) } catch (e: Exception) { Log.w(TAG, "nsd", e) }
    }

    @Suppress("DEPRECATION")
    private fun resolveNext() {
        if (resolving) return
        val info = resolveQueue.removeFirstOrNull() ?: return
        resolving = true
        nsd.resolveService(info, object : NsdManager.ResolveListener {
            override fun onResolveFailed(i: NsdServiceInfo, code: Int) {
                activity.runOnUiThread { resolving = false; resolveNext() }
            }
            override fun onServiceResolved(i: NsdServiceInfo) {
                val host = i.host?.hostAddress
                if (host != null && !host.contains(':')) {
                    val room = i.attributes["room"]?.let { String(it) } ?: ""
                    val o = JSONObject().put("name", i.serviceName).put("host", host).put("port", i.port).put("room", room)
                    activity.js("window.__ggNative&&window.__ggNative.onDiscovered&&window.__ggNative.onDiscovered($o)")
                }
                activity.runOnUiThread { resolving = false; resolveNext() }
            }
        })
    }

    @JavascriptInterface
    fun stopDiscovery() = activity.runOnUiThread {
        discovery?.let { runCatching { nsd.stopServiceDiscovery(it) } }
        discovery = null
        multicast?.let { runCatching { it.release() } }
        multicast = null
    }

    fun destroy() {
        stopDiscovery()
        screens.stop()
        unregisterGyro()
        sensorThread.quitSafely()
        current?.close()
    }

    companion object {
        private const val TAG = "GyroGolfPhone"
        const val SERVICE_TYPE = "_gyrogolf._tcp."
    }
}
