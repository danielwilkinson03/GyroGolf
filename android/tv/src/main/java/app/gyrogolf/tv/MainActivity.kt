package app.gyrogolf.tv

import android.annotation.SuppressLint
import android.os.Bundle
import android.view.View
import android.view.WindowManager
import android.webkit.WebResourceRequest
import android.webkit.WebResourceResponse
import android.webkit.WebChromeClient
import android.webkit.WebView
import android.webkit.WebViewClient
import androidx.activity.ComponentActivity
import androidx.activity.OnBackPressedCallback
import androidx.webkit.WebViewAssetLoader
import org.json.JSONObject

/**
 * Hosts the whole game in a WebView: three.js rendering, physics, rules and the room logic are the
 * shared JavaScript from this repo. Kotlin only adds what a web page can't do on its own: a LAN
 * WebSocket server for the phones, network discovery, on-device course storage and an
 * allow-listed fetch proxy (no CORS limits, proper User-Agent for OpenStreetMap).
 */
class MainActivity : ComponentActivity() {
    lateinit var web: WebView
    private lateinit var server: GameServer
    private lateinit var discovery: TvDiscovery
    private lateinit var api: LocalApi

    @SuppressLint("SetJavaScriptEnabled")
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        window.addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
        // Lets `chrome://inspect` debug the game over adb (sideloaded builds only).
        WebView.setWebContentsDebuggingEnabled(true)

        api = LocalApi(this)
        val assets = WebViewAssetLoader.Builder()
            .addPathHandler("/assets/", WebViewAssetLoader.AssetsPathHandler(this))
            .build()

        web = WebView(this)
        web.setBackgroundColor(0xFF0B2A14.toInt())
        with(web.settings) {
            javaScriptEnabled = true
            domStorageEnabled = true
            mediaPlaybackRequiresUserGesture = false
            allowFileAccess = false
            allowContentAccess = false
        }
        web.webChromeClient = WebChromeClient() // enables alert()/confirm() dialogs
        web.webViewClient = object : WebViewClient() {
            override fun shouldInterceptRequest(view: WebView, request: WebResourceRequest): WebResourceResponse? {
                val url = request.url
                if (url.host != WebViewAssetLoader.DEFAULT_DOMAIN) return null
                return api.handle(url) ?: assets.shouldInterceptRequest(url)
            }

            // Never navigate away from the bundled game.
            override fun shouldOverrideUrlLoading(view: WebView, request: WebResourceRequest) =
                request.url.host != WebViewAssetLoader.DEFAULT_DOMAIN
        }

        server = GameServer(this)
        server.startOnFreePort()
        discovery = TvDiscovery(this, server.port)
        web.addJavascriptInterface(TvBridge(this, server, discovery, api), "GyroNative")

        setContentView(web)
        hideSystemUi()
        web.loadUrl("https://${WebViewAssetLoader.DEFAULT_DOMAIN}/assets/display/index.html")
        web.requestFocus()

        onBackPressedDispatcher.addCallback(this, object : OnBackPressedCallback(true) {
            override fun handleOnBackPressed() {
                js("window.__ggNative && window.__ggNative.onBack ? window.__ggNative.onBack() : null")
            }
        })
    }

    /** Run JavaScript in the page from any thread. */
    fun js(code: String) {
        runOnUiThread { if (!isDestroyed) web.evaluateJavascript(code, null) }
    }

    fun callHook(name: String, vararg args: Any) {
        val list = args.joinToString(",") { if (it is String) JSONObject.quote(it) else it.toString() }
        js("window.__ggNative && window.__ggNative.$name && window.__ggNative.$name($list)")
    }

    private fun hideSystemUi() {
        @Suppress("DEPRECATION")
        window.decorView.systemUiVisibility = (View.SYSTEM_UI_FLAG_FULLSCREEN or View.SYSTEM_UI_FLAG_HIDE_NAVIGATION
            or View.SYSTEM_UI_FLAG_IMMERSIVE_STICKY or View.SYSTEM_UI_FLAG_LAYOUT_STABLE)
    }

    override fun onResume() { super.onResume(); web.onResume(); hideSystemUi() }
    override fun onPause() { web.onPause(); super.onPause() }

    override fun onDestroy() {
        discovery.stop()
        server.shutdown()
        web.destroy()
        super.onDestroy()
    }
}
