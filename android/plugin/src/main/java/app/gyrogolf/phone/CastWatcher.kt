package app.gyrogolf.phone

import android.app.Activity
import android.content.ActivityNotFoundException
import android.content.Intent
import android.hardware.display.DisplayManager
import android.media.MediaRouter
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.provider.Settings
import android.view.Display
import android.view.WindowManager
import java.util.function.Consumer

/**
 * Notices when the game is on another screen. Android has no single answer, so this combines three:
 * the app's window is being captured (Android 15+, how Google Cast sends the screen; a screen
 * recording looks the same), a remote video route is selected, or a second display is plugged in.
 */
class CastWatcher(private val activity: Activity, private val onChange: (Boolean) -> Unit, private val onTv: (Boolean) -> Unit) {
    var casting = false
        private set

    /** The screen an app may draw its own picture on, if there is one. */
    var tv: Display? = null
        private set

    private val displays = activity.getSystemService(DisplayManager::class.java)
    private val router = activity.getSystemService(MediaRouter::class.java)
    private val windows = activity.getSystemService(WindowManager::class.java)
    private var captured = false
    private val captureCallback = Consumer<Int> { state -> setCaptured(state) }

    private val displayListener = object : DisplayManager.DisplayListener {
        override fun onDisplayAdded(id: Int) = check()
        override fun onDisplayRemoved(id: Int) = check()
        override fun onDisplayChanged(id: Int) = Unit
    }

    fun start() {
        displays.registerDisplayListener(displayListener, Handler(Looper.getMainLooper()))
        if (Build.VERSION.SDK_INT >= 35) {
            setCaptured(windows.addScreenRecordingCallback(activity.mainExecutor, captureCallback))
        }
        check()
    }

    fun stop() {
        displays.unregisterDisplayListener(displayListener)
        if (Build.VERSION.SDK_INT >= 35) windows.removeScreenRecordingCallback(captureCallback)
    }

    /** The TV refused the picture. The next check offers it again, as when the player picks it once more. */
    fun forgetTv() {
        tv = null
    }

    fun check() {
        val route = router.getSelectedRoute(MediaRouter.ROUTE_TYPE_LIVE_VIDEO)
        val remote = route?.playbackType == MediaRouter.RouteInfo.PLAYBACK_TYPE_REMOTE
        val before = tv
        tv = displays.getDisplays(DisplayManager.DISPLAY_CATEGORY_PRESENTATION).firstOrNull()
        val now = captured || remote || tv != null
        if (now != casting) {
            casting = now
            onChange(now)
        }
        if (tv?.displayId != before?.displayId) {
            // Another TV in the same moment is still a new place to draw.
            if (before != null) onTv(false)
            if (tv != null) onTv(true)
        }
    }

    /** Every screen Android offers, without their names: size, and whether an app may draw its own picture on it. */
    fun screens(): String {
        val ownPicture = displays.getDisplays(DisplayManager.DISPLAY_CATEGORY_PRESENTATION).map { it.displayId }
        return displays.displays.joinToString {
            "${it.mode.physicalWidth}x${it.mode.physicalHeight}" + if (it.displayId in ownPicture) " own picture" else ""
        }
    }

    private fun setCaptured(state: Int) {
        captured = Build.VERSION.SDK_INT >= 35 && state == WindowManager.SCREEN_RECORDING_STATE_VISIBLE
        check()
    }

    companion object {
        fun openPicker(activity: Activity): Boolean = try {
            activity.startActivity(Intent(Settings.ACTION_CAST_SETTINGS))
            true
        } catch (_: ActivityNotFoundException) {
            false
        }
    }
}
