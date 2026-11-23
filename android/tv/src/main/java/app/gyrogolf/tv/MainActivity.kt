package app.gyrogolf.tv

import android.annotation.SuppressLint
import android.os.Bundle
import android.util.Log
import android.view.View
import android.webkit.RenderProcessGoneDetail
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
    companion object { private const val TAG = "GyroGolfTv" }

    lateinit var web: WebView
    private lateinit var server: GameServer
    private lateinit var discovery: TvDiscovery
    private lateinit var api: LocalApi
    private lateinit var bridge: TvBridge
    private lateinit var assetLoader: WebViewAssetLoader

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

        server = GameServer(this)
        server.startOnFreePort()
        discovery = TvDiscovery(this, server.port)
        bridge = TvBridge(this, server, discovery, api)
        assetLoader = assets
        createWebView()
        hideSystemUi()
        Log.i(TAG, "onCreate: server on ${server.port}")

        onBackPressedDispatcher.addCallback(this, object : OnBackPressedCallback(true) {
            override fun handleOnBackPressed() {
                js("window.__ggNative && window.__ggNative.onBack ? window.__ggNative.onBack() : null")
            }
        })
    }

    private fun createWebView() {
        val web = WebView(this)
        this.web = web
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
                return api.handle(url) ?: assetLoader.shouldInterceptRequest(url)
            }

            // Never navigate away from the bundled game.
            override fun shouldOverrideUrlLoading(view: WebView, request: WebResourceRequest) =
                request.url.host != WebViewAssetLoader.DEFAULT_DOMAIN

            // A crashed or killed renderer (e.g. low memory) must not take the whole app down:
            // rebuild the page; the native server keeps running and phones rejoin the same room.
            override fun onRenderProcessGone(view: WebView, detail: RenderProcessGoneDetail): Boolean {
                Log.w(TAG, "WebView renderer gone (crashed=${detail.didCrash()}, priority=${detail.rendererPriorityAtExit()}); rebuilding")
                (view.parent as? android.view.ViewGroup)?.removeView(view)
                view.destroy()
                createWebView()
                return true
            }
        }

        web.addJavascriptInterface(bridge, "GyroNative")
        setContentView(web)
        web.loadUrl("https://${WebViewAssetLoader.DEFAULT_DOMAIN}/assets/display/index.html")
        web.requestFocus()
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
        Log.i(TAG, "onDestroy (finishing=$isFinishing)")
        discovery.stop()
        server.shutdown()
        web.destroy()
        super.onDestroy()
    }
}
