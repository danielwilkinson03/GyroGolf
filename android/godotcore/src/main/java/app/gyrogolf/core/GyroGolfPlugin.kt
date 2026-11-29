package app.gyrogolf.core

import android.annotation.SuppressLint
import android.app.Activity
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.hardware.Sensor
import android.hardware.SensorEvent
import android.hardware.SensorEventListener
import android.hardware.SensorManager
import android.hardware.display.DisplayManager
import android.media.MediaRouter
import android.os.BatteryManager
import android.os.Build
import android.os.Handler
import android.os.HandlerThread
import android.os.Looper
import android.os.PowerManager
import android.os.Process
import android.os.VibrationEffect
import android.os.Vibrator
import android.os.VibratorManager
import android.provider.Settings
import android.util.Log
import android.view.View
import android.view.WindowManager
import android.webkit.JavascriptInterface
import android.webkit.WebView
import android.widget.FrameLayout
import app.gyrogolf.common.GameWebView
import app.gyrogolf.common.LocalApi
import app.gyrogolf.common.PerfMemory
import org.godotengine.godot.Godot
import org.godotengine.godot.plugin.GodotPlugin
import org.godotengine.godot.plugin.SignalInfo
import org.godotengine.godot.plugin.UsedByGodot
import org.json.JSONObject
import java.util.concurrent.ConcurrentLinkedQueue
import java.util.function.Consumer

/**
 * Native side of the phone-only game. Godot draws; this plugin supplies:
 *  - the game core (public/core: swing detector, physics, rules) in a hidden WebView;
 *  - the gyroscope at 200 Hz on its own high-priority thread, straight into the core (never
 *    through Godot's frame loop, so rendering can't disturb swing timing);
 *  - "Cast to TV" (system cast picker) and detection of when the screen is being cast;
 *  - thermal state/headroom, battery, vibration, and perf lines in logcat (GyroGolfPerf).
 * Signals: core_event(json) for game events, device_event(json) for cast/thermal/battery.
 */
class GyroGolfPlugin(godot: Godot) : GodotPlugin(godot) {
    override fun getPluginName() = "GyroGolf"
    override fun getPluginSignals() = setOf(
        SignalInfo("core_event", String::class.java),
        SignalInfo("device_event", String::class.java),
    )

    private val main = Handler(Looper.getMainLooper())
    private var holder: FrameLayout? = null

    /** (Re)create the core's WebView; after a renderer crash the game re-initialises from scratch. */
    private fun makeCore(activity: Activity) {
        val w = GameWebView.create(activity, api, CoreBridge(), "core/index.html") { gone ->
            Log.w(TAG, "core WebView renderer gone; rebuilding")
            holder?.removeView(gone)
            gone.destroy()
            coreReady = false
            emitDevice(JSONObject().put("t", "coreRestarted"))
            main.post { this.activity?.let { makeCore(it) } }
        }
        holder?.addView(w, FrameLayout.LayoutParams(1, 1))
        web = w
        Log.i(TAG, "game core loading")
    }
    private var web: WebView? = null
    private var coreReady = false
    private val pendingCmds = ArrayList<String>()
    private lateinit var api: LocalApi
    private var memory: PerfMemory? = null

    // ---------------- lifecycle ----------------
    override fun onMainCreate(activity: Activity?): View? {
        if (activity == null) return null
        WebView.setWebContentsDebuggingEnabled(true)
        api = LocalApi(activity, "GyroGolf/${version(activity)} (phone golf game)", "core/")
        memory = PerfMemory(activity)
        val holder = FrameLayout(activity)
        this.holder = holder
        // Invisible: the core draws nothing, but an attached WebView keeps its timers running.
        holder.alpha = 0f
        makeCore(activity)
        activity.window.addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
        watchCast(activity)
        watchThermal(activity)
        main.postDelayed(deviceTick, 1000)
        return holder
    }

    override fun onMainResume() { super.onMainResume(); startGyro(); checkCast() }
    override fun onMainPause() { stopGyro(); super.onMainPause() }
    override fun onMainDestroy() {
        stopGyro()
        sensorThread?.quitSafely()
        sensorThread = null
        main.removeCallbacks(deviceTick)
        web?.destroy()
        super.onMainDestroy()
    }

    private fun version(c: Context) = runCatching { c.packageManager.getPackageInfo(c.packageName, 0).versionName }.getOrNull() ?: "?"

    // ---------------- game core ----------------
    inner class CoreBridge {
        @JavascriptInterface fun emit(json: String) = signal("core_event", json)
        @JavascriptInterface fun ready() {
            main.post {
                coreReady = true
                Log.i(TAG, "game core ready")
                for (c in pendingCmds) runCmd(c)
                pendingCmds.clear()
                signal("core_event", "{\"t\":\"coreReady\"}")
            }
        }
        private val store get() = activity!!.getSharedPreferences("gyrogolf", Context.MODE_PRIVATE)
        @JavascriptInterface fun loadPrefs(): String = store.getString("prefs", "") ?: ""
        @JavascriptInterface fun savePrefs(json: String) { store.edit().putString("prefs", json).commit() }
        @JavascriptInterface fun vibrate(ms: Int) = this@GyroGolfPlugin.vibrate(ms)
        // The core runs the same page code as the TV app; these keep it happy if it asks.
        @JavascriptInterface fun logPerf(json: String) = Log.i("GyroGolfPerf", json)
    }

    /**
     * Whether the core has finished loading. Godot asks this right after connecting its signals:
     * the core can be ready before Godot's scene exists, and a one-off "coreReady" signal sent before
     * the connection was lost (build 11 sat on "Starting…" forever).
     */
    @UsedByGodot
    fun isCoreReady(): Boolean = coreReady

    /** A command for the game core (JSON, see docs/CORE_PROTOCOL.md). */
    @UsedByGodot
    fun cmd(json: String) {
        main.post { if (coreReady) runCmd(json) else pendingCmds.add(json) }
    }

    private fun runCmd(json: String) {
        web?.evaluateJavascript("window.GG && GG.cmd(${JSONObject.quote(json)})", null)
    }

    // ---------------- gyroscope: 200 Hz, own thread ----------------
    // Created on demand: Godot can destroy and recreate its activity with the same plugin object
    // (e.g. falling back from Vulkan to OpenGL), and a quit thread can't take sensor events.
    private var sensorThread: HandlerThread? = null
    private var sensorHandler: Handler = Handler(Looper.getMainLooper())

    private fun sensorLooper(): Handler {
        val t = sensorThread
        if (t == null || !t.isAlive) {
            val nt = HandlerThread("gyro", Process.THREAD_PRIORITY_URGENT_DISPLAY).apply { start() }
            sensorThread = nt
            sensorHandler = Handler(nt.looper)
        }
        return sensorHandler
    }
    private val pending = ConcurrentLinkedQueue<DoubleArray>()
    @Volatile private var gyroOn = false
    @Volatile private var baseNs = 0L
    @Volatile private var measuredHz = 0.0
    private var rateCount = 0
    private var rateStart = 0L

    private val listener = object : SensorEventListener {
        override fun onSensorChanged(e: SensorEvent) {
            if (baseNs == 0L) baseNs = e.timestamp
            pending.add(doubleArrayOf((e.timestamp - baseNs) / 1_000_000.0, e.values[0].toDouble(), e.values[1].toDouble(), e.values[2].toDouble()))
            rateCount++
            if (rateStart == 0L) rateStart = e.timestamp
            if (e.timestamp - rateStart > 2_000_000_000L) { measuredHz = rateCount * 1e9 / (e.timestamp - rateStart); rateCount = 0; rateStart = e.timestamp }
        }
        override fun onAccuracyChanged(sensor: Sensor?, accuracy: Int) {}
    }

    // Batches of samples, each with its own hardware timestamp, every ~16 ms.
    private val flusher = object : Runnable {
        override fun run() {
            if (!gyroOn) return
            if (pending.isNotEmpty() && coreReady) {
                val sb = StringBuilder("window.GG&&GG.gyro([")
                var first = true
                while (true) {
                    val s = pending.poll() ?: break
                    if (!first) sb.append(',')
                    first = false
                    sb.append(s[0]).append(',').append(s[1]).append(',').append(s[2]).append(',').append(s[3])
                }
                sb.append("])")
                val js = sb.toString()
                main.post { web?.evaluateJavascript(js, null) }
            } else if (!coreReady) pending.clear()
            sensorHandler.postDelayed(this, 16)
        }
    }

    private fun startGyro() {
        val a = activity ?: return
        if (gyroOn) return
        val sm = a.getSystemService(Context.SENSOR_SERVICE) as SensorManager
        val g = sm.getDefaultSensor(Sensor.TYPE_GYROSCOPE) ?: return
        val h = sensorLooper()
        gyroOn = true
        sm.registerListener(listener, g, 5_000, h) // 200 Hz
        h.post(flusher)
    }

    private fun stopGyro() {
        val a = activity ?: return
        if (!gyroOn) return
        gyroOn = false
        (a.getSystemService(Context.SENSOR_SERVICE) as SensorManager).unregisterListener(listener)
        pending.clear()
    }

    @UsedByGodot
    fun gyroInfo(): String {
        val sm = activity?.getSystemService(Context.SENSOR_SERVICE) as? SensorManager ?: return "none"
        val g = sm.getDefaultSensor(Sensor.TYPE_GYROSCOPE) ?: return "none"
        return "${g.name} ${"%.0f".format(measuredHz)} Hz"
    }

    // ---------------- Cast ----------------
    /** Open the system screen-cast picker (Pixel: Settings > Connected devices > Cast). */
    @UsedByGodot
    fun openCast(): Boolean {
        val a = activity ?: return false
        for (action in listOf("android.settings.CAST_SETTINGS", Settings.ACTION_WIRELESS_SETTINGS)) {
            try { a.startActivity(Intent(action).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)); return true } catch (_: Exception) {}
        }
        return false
    }

    @Volatile private var recording = false
    @Volatile private var casting = false
    private var castSource = ""

    @SuppressLint("NewApi")
    private fun watchCast(a: Activity) {
        // Android 15+: told directly when this app's window is being cast/recorded.
        if (Build.VERSION.SDK_INT >= 35) {
            runCatching {
                val wm = a.getSystemService(WindowManager::class.java)
                val cb = Consumer<Int> { st -> recording = st == WindowManager.SCREEN_RECORDING_STATE_VISIBLE; checkCast() }
                val st = wm.addScreenRecordingCallback(a.mainExecutor, cb)
                recording = st == WindowManager.SCREEN_RECORDING_STATE_VISIBLE
            }.onFailure { Log.w(TAG, "screen recording callback unavailable", it) }
        }
        (a.getSystemService(Context.DISPLAY_SERVICE) as DisplayManager).registerDisplayListener(object : DisplayManager.DisplayListener {
            override fun onDisplayAdded(id: Int) = checkCast()
            override fun onDisplayRemoved(id: Int) = checkCast()
            override fun onDisplayChanged(id: Int) {}
        }, main)
        checkCast()
    }

    private fun checkCast() {
        val a = activity ?: return
        var on = false
        var src = ""
        if (recording) { on = true; src = "screen-recording-callback" }
        runCatching {
            @Suppress("DEPRECATION")
            val r = (a.getSystemService(Context.MEDIA_ROUTER_SERVICE) as MediaRouter).getSelectedRoute(MediaRouter.ROUTE_TYPE_LIVE_VIDEO)
            if (r != null && r != (a.getSystemService(Context.MEDIA_ROUTER_SERVICE) as MediaRouter).defaultRoute && r.playbackType == MediaRouter.RouteInfo.PLAYBACK_TYPE_REMOTE) { on = true; src += " media-route:${r.name}" }
        }
        val dm = a.getSystemService(Context.DISPLAY_SERVICE) as DisplayManager
        val pres = dm.getDisplays(DisplayManager.DISPLAY_CATEGORY_PRESENTATION)
        if (pres.isNotEmpty()) { on = true; src += " presentation-display:${pres.joinToString { it.name }}" }
        if (on != casting || src != castSource) {
            casting = on; castSource = src.trim()
            Log.i(TAG, "cast state: $casting ($castSource)")
            emitDevice(JSONObject().put("t", "cast").put("on", casting).put("source", castSource))
        }
    }

    // ---------------- thermals, battery ----------------
    @Volatile private var thermal = 0

    private fun watchThermal(a: Activity) {
        if (Build.VERSION.SDK_INT < 29) return
        val pm = a.getSystemService(PowerManager::class.java)
        thermal = pm.currentThermalStatus
        pm.addThermalStatusListener(a.mainExecutor) { st -> thermal = st; deviceTick.run() }
    }

    private fun deviceJson(): JSONObject {
        val a = activity ?: return JSONObject()
        val pm = a.getSystemService(PowerManager::class.java)
        val i = a.registerReceiver(null, IntentFilter(Intent.ACTION_BATTERY_CHANGED))
        val level = i?.getIntExtra(BatteryManager.EXTRA_LEVEL, -1) ?: -1
        val scale = i?.getIntExtra(BatteryManager.EXTRA_SCALE, 100) ?: 100
        val o = JSONObject().put("t", "device").put("thermal", thermal)
            .put("battery", if (level >= 0) level * 100 / maxOf(1, scale) else -1)
            .put("charging", (i?.getIntExtra(BatteryManager.EXTRA_PLUGGED, 0) ?: 0) != 0)
            .put("batteryTempC", (i?.getIntExtra(BatteryManager.EXTRA_TEMPERATURE, 0) ?: 0) / 10.0)
            .put("saver", pm.isPowerSaveMode).put("cast", casting).put("gyroHz", Math.round(measuredHz))
        if (Build.VERSION.SDK_INT >= 30) { val h = pm.getThermalHeadroom(10); if (!h.isNaN()) o.put("headroom", Math.round(h * 100) / 100.0) }
        return o
    }

    private val deviceTick = object : Runnable {
        override fun run() {
            main.removeCallbacks(this)
            emitDevice(deviceJson())
            main.postDelayed(this, 5000)
        }
    }

    private fun emitDevice(o: JSONObject) = signal("device_event", o.toString())

    /** Signals are delivered on Godot's thread, whichever thread produced them. */
    private fun signal(name: String, json: String) = runOnRenderThread { emitSignal(name, json) }

    /** Frame stats from Godot -> logcat (adb logcat -s GyroGolfPerf), with memory, thermal and battery. */
    @UsedByGodot
    fun logPerf(json: String) {
        val o = runCatching { JSONObject(json) }.getOrNull() ?: return
        memory?.addTo(o)
        val d = deviceJson()
        for (k in listOf("thermal", "headroom", "battery", "charging", "batteryTempC", "saver", "cast", "gyroHz")) if (d.has(k)) o.put(k, d.get(k))
        Log.i("GyroGolfPerf", o.toString())
    }

    /** Smoke-test milestones (scripts/smoke-android.sh reads them): adb logcat -s GyroGolfSmoke */
    @UsedByGodot
    fun smoke(json: String) { Log.i("GyroGolfSmoke", json) }

    @UsedByGodot
    fun vibrate(ms: Int) {
        val a = activity ?: return
        val v: Vibrator? = if (Build.VERSION.SDK_INT >= 31) (a.getSystemService(Context.VIBRATOR_MANAGER_SERVICE) as VibratorManager).defaultVibrator
        else @Suppress("DEPRECATION") (a.getSystemService(Context.VIBRATOR_SERVICE) as Vibrator)
        v?.vibrate(VibrationEffect.createOneShot(ms.coerceIn(1, 500).toLong(), VibrationEffect.DEFAULT_AMPLITUDE))
    }

    companion object { private const val TAG = "GyroGolfCore" }
}
