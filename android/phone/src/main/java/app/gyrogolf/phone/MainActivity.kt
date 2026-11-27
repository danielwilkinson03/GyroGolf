package app.gyrogolf.phone

import android.annotation.SuppressLint
import android.content.Intent
import android.os.Bundle
import android.view.WindowManager
import android.webkit.WebResourceRequest
import android.webkit.WebResourceResponse
import android.webkit.WebChromeClient
import android.webkit.WebView
import android.webkit.WebViewClient
import androidx.activity.ComponentActivity
import androidx.webkit.WebViewAssetLoader
import com.journeyapps.barcodescanner.ScanContract
import com.journeyapps.barcodescanner.ScanOptions
import org.json.JSONObject

/**
 * Phone controller. The UI and the swing detector are the shared JavaScript (public/controller +
 * shared/swing.js); Kotlin supplies the native gyroscope stream, the LAN WebSocket, vibration,
 * QR scanning, network discovery and keeps the screen awake in portrait. It can also host the game
 * itself ([HostSession]): render it here and stream the picture to the TV app.
 */
class MainActivity : ComponentActivity() {
    lateinit var web: WebView
    private lateinit var bridge: PhoneBridge
    /** This phone running and rendering the game, with the TV as its screen. */
    val host by lazy { HostSession(this) }
    var pendingLink: String? = null

    private val scanner = registerForActivityResult(ScanContract()) { result ->
        callHook("onQr", result.contents ?: "")
    }

    @SuppressLint("SetJavaScriptEnabled")
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        window.addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
        WebView.setWebContentsDebuggingEnabled(true)
        pendingLink = intent?.dataString

        val assets = WebViewAssetLoader.Builder()
            .addPathHandler("/assets/", WebViewAssetLoader.AssetsPathHandler(this))
            .build()
        web = WebView(this)
        web.setBackgroundColor(0xFF0B2A14.toInt())
        with(web.settings) {
            javaScriptEnabled = true
            domStorageEnabled = true
            allowFileAccess = false
            allowContentAccess = false
        }
        web.webChromeClient = WebChromeClient() // enables alert()/confirm() dialogs
        web.webViewClient = object : WebViewClient() {
            override fun shouldInterceptRequest(view: WebView, request: WebResourceRequest): WebResourceResponse? =
                assets.shouldInterceptRequest(request.url)

            override fun shouldOverrideUrlLoading(view: WebView, request: WebResourceRequest) =
                request.url.host != WebViewAssetLoader.DEFAULT_DOMAIN
        }
        bridge = PhoneBridge(this)
        web.addJavascriptInterface(bridge, "GyroNative")
        setContentView(web)
        web.loadUrl("https://${WebViewAssetLoader.DEFAULT_DOMAIN}/assets/controller/index.html")
    }

    fun scanQr() = runOnUiThread {
        scanner.launch(
            ScanOptions()
                .setDesiredBarcodeFormats(ScanOptions.QR_CODE)
                .setPrompt("Point at the QR code on the TV")
                .setBeepEnabled(false)
                .setOrientationLocked(true),
        )
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        intent.dataString?.let { callHook("onLink", it) }
    }

    fun js(code: String) = runOnUiThread { if (!isDestroyed) web.evaluateJavascript(code, null) }

    fun callHook(name: String, vararg args: Any) {
        val list = args.joinToString(",") { if (it is String) JSONObject.quote(it) else it.toString() }
        js("window.__ggNative && window.__ggNative.$name && window.__ggNative.$name($list)")
    }

    override fun onResume() { super.onResume(); web.onResume(); bridge.resume() }
    override fun onPause() { bridge.pause(); web.onPause(); super.onPause() }
    override fun onDestroy() { host.stop(); bridge.destroy(); web.destroy(); super.onDestroy() }
}
