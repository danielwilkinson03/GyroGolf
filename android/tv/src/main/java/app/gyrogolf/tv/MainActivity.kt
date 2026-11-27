package app.gyrogolf.tv

import android.content.Context
import android.content.Intent
import android.os.Bundle
import android.util.Log
import android.view.View
import android.view.WindowManager
import android.webkit.WebView
import androidx.activity.ComponentActivity
import androidx.activity.OnBackPressedCallback
import app.gyrogolf.common.Advertiser
import app.gyrogolf.common.GameBridge
import app.gyrogolf.common.GameHost
import app.gyrogolf.common.GameServer
import app.gyrogolf.common.GameWebView
import app.gyrogolf.common.LocalApi
import org.json.JSONObject

/**
 * Two jobs:
 *  1. Screen for a phone host (the new default): [ScreenLink] waits for a phone that renders the game
 *     and streams it here; [ScreenActivity] just decodes and shows that picture.
 *  2. Fallback: the whole game runs here in a WebView (three.js, physics, rules and room logic are the
 *     shared JavaScript), with a LAN WebSocket server for the phones, discovery, course storage and an
 *     allow-listed fetch proxy.
 */
class MainActivity : ComponentActivity(), GameHost {
    companion object { private const val TAG = "GyroGolfTv" }

    lateinit var web: WebView
    private lateinit var server: GameServer
    private lateinit var advertiser: Advertiser
    private lateinit var api: LocalApi
    private lateinit var bridge: GameBridge
    private var started = false

    override val context: Context get() = this
    override val versionName: String get() = BuildConfig.VERSION_NAME

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        window.addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
        // Lets `chrome://inspect` debug the game over adb (sideloaded builds only).
        WebView.setWebContentsDebuggingEnabled(true)

        api = LocalApi(this, "GyroGolf/${BuildConfig.VERSION_NAME} (Android TV golf game)")
        server = GameServer { name, args -> callHook(name, *args) }
        server.startOnFreePort()
        advertiser = Advertiser(this, server.port)
        bridge = GameBridge(this, server, advertiser, api)
        createWebView()
        hideSystemUi()
        Log.i(TAG, "onCreate: game server on ${server.port}")

        // Phone-host mode: accept a picture stream; a connecting phone takes over the screen.
        ScreenLink.start(applicationContext) { runOnUiThread { showScreen() } }

        onBackPressedDispatcher.addCallback(this, object : OnBackPressedCallback(true) {
            override fun handleOnBackPressed() {
                js("window.__ggNative && window.__ggNative.onBack ? window.__ggNative.onBack() : null")
            }
        })
    }

    private fun showScreen() {
        if (isDestroyed) return
        startActivity(Intent(this, ScreenActivity::class.java).addFlags(Intent.FLAG_ACTIVITY_SINGLE_TOP))
    }

    private fun createWebView() {
        web = GameWebView.create(this, api, bridge, "display/index.html") { gone ->
            (gone.parent as? android.view.ViewGroup)?.removeView(gone)
            gone.destroy()
            createWebView()
        }
        setContentView(web)
        web.requestFocus()
    }

    /** Run JavaScript in the page from any thread. */
    fun js(code: String) {
        runOnUiThread { if (!isDestroyed) web.evaluateJavascript(code, null) }
    }

    fun callHook(name: String, vararg args: Any) = js(GameWebView.hookJs(name, args))

    override fun deviceExtras(o: JSONObject) {
        // Where a phone host can stream to (shown in the lobby).
        o.put("role", "tv").put("screenIp", Advertiser.lanAddress()).put("screenPort", app.gyrogolf.common.StreamProtocol.PORT)
    }
    override fun exit() { runOnUiThread { finish() } }

    private fun hideSystemUi() {
        @Suppress("DEPRECATION")
        window.decorView.systemUiVisibility = (View.SYSTEM_UI_FLAG_FULLSCREEN or View.SYSTEM_UI_FLAG_HIDE_NAVIGATION
            or View.SYSTEM_UI_FLAG_IMMERSIVE_STICKY or View.SYSTEM_UI_FLAG_LAYOUT_STABLE)
    }

    // While the phone's picture is showing, the TV's own game does no work at all (no timers, no frames).
    override fun onStart() { super.onStart(); if (started) web.resumeTimers(); started = true }
    override fun onStop() { web.pauseTimers(); super.onStop() }
    override fun onResume() {
        super.onResume(); web.onResume(); hideSystemUi()
        if (ScreenLink.active) showScreen() // a phone is streaming: go back to its picture
    }
    override fun onPause() { web.onPause(); super.onPause() }

    override fun onDestroy() {
        Log.i(TAG, "onDestroy (finishing=$isFinishing)")
        ScreenLink.stop()
        advertiser.stop()
        server.shutdown()
        web.destroy()
        super.onDestroy()
    }
}
