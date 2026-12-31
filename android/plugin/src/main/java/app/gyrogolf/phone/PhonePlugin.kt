package app.gyrogolf.phone

import android.app.Activity
import android.os.VibrationEffect
import android.os.Vibrator
import android.util.Log
import android.view.View
import android.view.WindowManager
import com.google.mlkit.vision.barcode.common.Barcode
import com.google.mlkit.vision.codescanner.GmsBarcodeScannerOptions
import com.google.mlkit.vision.codescanner.GmsBarcodeScanning
import org.godotengine.godot.Godot
import org.godotengine.godot.plugin.GodotPlugin
import org.godotengine.godot.plugin.SignalInfo
import org.godotengine.godot.plugin.UsedByGodot
import java.io.File

/**
 * The phone hardware, for game/platform/platform.gd, the only script that talks to this.
 * Godot may destroy and recreate its activity but keep this object, so everything tied to the
 * activity starts in onMainCreate and stops in onMainDestroy.
 */
class PhonePlugin(godot: Godot) : GodotPlugin(godot) {
    private var sensors: MotionSensors? = null
    private var cast: CastWatcher? = null
    private var device: DeviceWatcher? = null
    @Volatile private var motionWanted = false
    @Volatile private var resumed = false
    private var pendingLink: String? = null
    private var listening = false
    private var video: VideoWriter? = null
    @Volatile private var tv: TvPicture? = null
    /** Width and height of the game's picture for the TV, null while it isn't wanted. */
    private var tvSize: Pair<Int, Int>? = null

    override fun getPluginName() = "GyroGolfPhone"

    override fun getPluginSignals() = setOf(CAST, TV, DEVICE, LINK, SCAN_FAILED, VIDEO_DONE)

    override fun onMainCreate(activity: Activity?): View? {
        activity ?: return null
        if (sensors == null) {
            CrashReports.install(activity.applicationContext)
            sensors = MotionSensors(activity.applicationContext)
        }
        cast = CastWatcher(activity, { send(CAST, it) }, { onTv(it) }).also { it.start() }
        device = DeviceWatcher(activity) { sendDevice(it) }.also { it.start() }
        // The new watchers don't know what the game was last told.
        if (listening) refresh()
        return null
    }

    override fun onMainResume() {
        resumed = true
        updateSensors()
        cast?.check()
        showTv()
        readLink()
    }

    override fun onMainPause() {
        resumed = false
        updateSensors()
        // The game stands still now, so the TV shows whatever the phone does instead.
        hideTv()
    }

    override fun onMainDestroy() {
        hideTv()
        cast?.stop()
        cast = null
        device?.stop()
        device = null
    }

    /** Sends the current state. Called once the game listens, as signals sent before that are lost. */
    @UsedByGodot
    fun refresh() = runOnHostThread {
        cast?.let {
            send(CAST, it.casting)
            send(TV, it.tv != null)
        }
        device?.let { sendDevice(it.state) }
        listening = true
        sendPendingLink()
    }

    @UsedByGodot
    fun appVersion(): String =
        activity?.let { it.packageManager.getPackageInfo(it.packageName, 0).versionName } ?: "unknown"

    /** The number that grows with every published build. Huge if unknown, so nothing looks newer. */
    @UsedByGodot
    fun appBuild(): Int =
        activity?.let { it.packageManager.getPackageInfo(it.packageName, 0).longVersionCode.toInt() } ?: Int.MAX_VALUE

    @UsedByGodot
    fun screens(): String = cast?.screens() ?: ""

    /** Puts the game's own picture on the TV. Frames come with addTvFrame, laid out as TvPicture says. */
    @UsedByGodot
    fun startTv(width: Int, height: Int) = runOnHostThread {
        tvSize = width to height
        showTv()
    }

    @UsedByGodot
    fun stopTv() = runOnHostThread {
        tvSize = null
        hideTv()
    }

    @UsedByGodot
    fun addTvFrame(frame: ByteArray) {
        tv?.add(frame)
    }

    @UsedByGodot
    fun tvBacklog(): Int = tv?.backlog ?: 0

    private fun onTv(there: Boolean) {
        if (there) showTv() else hideTv()
        // A TV that has just refused the picture is not there after all.
        send(TV, there && cast?.tv != null)
    }

    private fun showTv() {
        val (width, height) = tvSize ?: return
        val a = activity ?: return
        val display = cast?.tv ?: return
        if (tv != null || !resumed) return
        try {
            tv = TvPicture(a, display, width, height).also { picture ->
                // Some Android versions close it by themselves, for example when the TV changes its resolution.
                picture.setOnDismissListener {
                    if (tv === picture) {
                        tv = null
                        showTv()
                    }
                }
                picture.show()
            }
        } catch (e: WindowManager.InvalidDisplayException) {
            // The TV went away this moment, or refuses. The game goes back to the phone.
            Log.w("GyroGolf", "no picture on the TV", e)
            cast?.forgetTv()
            send(TV, false)
        }
    }

    private fun hideTv() {
        val old = tv
        tv = null
        old?.dismiss()
    }

    @UsedByGodot
    fun hasMotion(): Boolean = sensors?.available ?: false

    @UsedByGodot
    fun startMotion() {
        sensors?.queue?.clear()
        motionWanted = true
        updateSensors()
    }

    @UsedByGodot
    fun stopMotion() {
        motionWanted = false
        updateSensors()
    }

    @UsedByGodot
    fun takeMotion(): DoubleArray = sensors?.queue?.take() ?: DoubleArray(0)

    @Synchronized
    private fun updateSensors() {
        if (motionWanted && resumed) sensors?.start() else sensors?.stop()
    }

    @UsedByGodot
    fun haptic(kind: String) {
        val effect = when (kind) {
            "tick" -> VibrationEffect.createPredefined(VibrationEffect.EFFECT_TICK)
            "address" -> VibrationEffect.createPredefined(VibrationEffect.EFFECT_CLICK)
            "strike" -> VibrationEffect.createOneShot(45, 255)
            "error" -> VibrationEffect.createPredefined(VibrationEffect.EFFECT_DOUBLE_CLICK)
            else -> return
        }
        activity?.getSystemService(Vibrator::class.java)?.vibrate(effect)
    }

    @UsedByGodot
    fun openCastPicker(): Boolean = activity?.let { CastWatcher.openPicker(it) } ?: false

    @UsedByGodot
    fun shareFile(path: String): Boolean = activity?.let { Sharing.share(it, path) } ?: false

    @UsedByGodot
    fun crashReports(): String = activity?.let { CrashReports.read(it) } ?: ""

    /** See VideoWriter. The answer comes as the video_done signal: "" or what went wrong. */
    @UsedByGodot
    fun startVideo(path: String, width: Int, height: Int, fps: Int, sound: ByteArray, soundRate: Int): Boolean {
        val context = activity?.applicationContext ?: return false
        cancelVideo()
        val publish = { file: File, confirm: () -> Boolean -> Gallery.addVideo(context, file, confirm) }
        video = VideoWriter(File(path), width, height, fps, sound, soundRate, publish) { send(VIDEO_DONE, it) }.also { it.start() }
        return true
    }

    @UsedByGodot
    fun addVideoFrame(rgba: ByteArray) {
        video?.add(rgba)
    }

    @UsedByGodot
    fun videoBacklog(): Int = video?.backlog ?: 0

    @UsedByGodot
    fun finishVideo() {
        video?.finish()
    }

    @UsedByGodot
    fun cancelVideo() {
        video?.cancel()
        video = null
    }

    /** Google's scanner: it has its own screen and needs no camera permission. */
    @UsedByGodot
    fun scanCode() = runOnHostThread {
        val a = activity ?: return@runOnHostThread
        val options = GmsBarcodeScannerOptions.Builder().setBarcodeFormats(Barcode.FORMAT_QR_CODE).build()
        GmsBarcodeScanning.getClient(a, options).startScan()
            .addOnSuccessListener { code -> code.rawValue?.let { send(LINK, it.take(MAX_LINK)) } }
            .addOnFailureListener { send(SCAN_FAILED, it.message ?: "unknown") }
    }

    /** The link that opened or reopened the app. Read once, so coming back later doesn't join again. */
    private fun readLink() {
        val intent = activity?.intent ?: return
        val link = intent.data?.toString() ?: return
        intent.data = null
        pendingLink = link.take(MAX_LINK)
        sendPendingLink()
    }

    private fun sendPendingLink() {
        val link = pendingLink ?: return
        if (!listening) return
        pendingLink = null
        send(LINK, link)
    }

    private fun sendDevice(s: DeviceState) = send(DEVICE, s.thermal, s.battery, s.charging, s.powerSaver)

    /** Godot's own thread is the one that may run game code. */
    private fun send(signal: SignalInfo, vararg values: Any) = runOnRenderThread { emitSignal(signal, *values) }

    private companion object {
        const val MAX_LINK = 512
        val BOOL = Boolean::class.javaObjectType
        val INT = Int::class.javaObjectType
        val CAST = SignalInfo("cast_changed", BOOL)
        val TV = SignalInfo("tv_changed", BOOL)
        val DEVICE = SignalInfo("device_changed", INT, INT, BOOL, BOOL)
        val LINK = SignalInfo("join_link", String::class.java)
        val SCAN_FAILED = SignalInfo("scan_failed", String::class.java)
        val VIDEO_DONE = SignalInfo("video_done", String::class.java)
    }
}
