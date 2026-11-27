package app.gyrogolf.tv

import android.graphics.Color
import android.os.Bundle
import android.os.SystemClock
import android.view.Gravity
import android.view.SurfaceHolder
import android.view.SurfaceView
import android.view.View
import android.view.WindowManager
import android.widget.FrameLayout
import android.widget.TextView
import androidx.activity.ComponentActivity
import androidx.activity.OnBackPressedCallback

/** Full-screen picture from the phone host. The TV does nothing here except decode video. */
class ScreenActivity : ComponentActivity() {
    private lateinit var status: TextView
    private var lastBack = 0L
    private val closeLater = Runnable { if (!ScreenLink.active) finish() }

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        window.addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
        val root = FrameLayout(this).apply { setBackgroundColor(Color.BLACK) }
        val view = SurfaceView(this)
        view.holder.addCallback(object : SurfaceHolder.Callback {
            override fun surfaceCreated(holder: SurfaceHolder) = ScreenLink.attach(holder.surface)
            override fun surfaceChanged(holder: SurfaceHolder, format: Int, width: Int, height: Int) {}
            override fun surfaceDestroyed(holder: SurfaceHolder) = ScreenLink.detach()
        })
        root.addView(view, FrameLayout.LayoutParams(-1, -1))
        status = TextView(this).apply {
            setTextColor(Color.WHITE); textSize = 22f; gravity = Gravity.CENTER
            setBackgroundColor(0xCC0B2A14.toInt()); setPadding(48, 32, 48, 32)
            text = "Connecting to ${ScreenLink.phoneName}…"
        }
        root.addView(status, FrameLayout.LayoutParams(-2, -2, Gravity.CENTER))
        setContentView(root)
        ScreenLink.onStatus = { msg -> runOnUiThread { showStatus(msg) } }
        hideSystemUi()
        onBackPressedDispatcher.addCallback(this, object : OnBackPressedCallback(true) {
            override fun handleOnBackPressed() {
                val now = SystemClock.uptimeMillis()
                if (now - lastBack < 2500) { ScreenLink.disconnect(); finish() }
                else { lastBack = now; showStatus("Press Back again to stop showing the phone"); status.postDelayed({ if (ScreenLink.active) showStatus(null) }, 2500) }
            }
        })
    }

    private fun showStatus(msg: String?) {
        status.visibility = if (msg == null) View.GONE else View.VISIBLE
        if (msg != null) status.text = msg
        status.removeCallbacks(closeLater)
        // Phone gone: wait a little for it to come back (Wi-Fi blip, app restart), then the TV lobby.
        if (!ScreenLink.active) status.postDelayed(closeLater, 10_000)
    }

    private fun hideSystemUi() {
        @Suppress("DEPRECATION")
        window.decorView.systemUiVisibility = (View.SYSTEM_UI_FLAG_FULLSCREEN or View.SYSTEM_UI_FLAG_HIDE_NAVIGATION
            or View.SYSTEM_UI_FLAG_IMMERSIVE_STICKY or View.SYSTEM_UI_FLAG_LAYOUT_STABLE)
    }

    override fun onResume() { super.onResume(); hideSystemUi(); if (!ScreenLink.active) showStatus("Waiting for the phone…") }
    override fun onDestroy() { if (ScreenLink.onStatus != null) ScreenLink.onStatus = null; super.onDestroy() }
}
