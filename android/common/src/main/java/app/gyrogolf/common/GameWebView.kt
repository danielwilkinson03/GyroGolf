package app.gyrogolf.common

import android.annotation.SuppressLint
import android.content.Context
import android.util.Log
import android.webkit.RenderProcessGoneDetail
import android.webkit.WebChromeClient
import android.webkit.WebResourceRequest
import android.webkit.WebResourceResponse
import android.webkit.WebView
import android.webkit.WebViewClient
import androidx.webkit.WebViewAssetLoader
import org.json.JSONObject

/**
 * The WebView that runs the game page (three.js rendering, physics, rules, room logic) with the
 * native bridge and the same-origin API. Used by the TV app and by a phone hosting the game.
 */
object GameWebView {
    const val ORIGIN = "https://${WebViewAssetLoader.DEFAULT_DOMAIN}"

    @SuppressLint("SetJavaScriptEnabled")
    fun create(context: Context, api: LocalApi, bridge: Any, page: String, onRendererGone: (WebView) -> Unit): WebView {
        val loader = WebViewAssetLoader.Builder()
            .addPathHandler("/assets/", WebViewAssetLoader.AssetsPathHandler(context))
            .build()
        val web = WebView(context)
        web.setBackgroundColor(0xFF0B2A14.toInt())
        with(web.settings) {
            javaScriptEnabled = true
            domStorageEnabled = true
            mediaPlaybackRequiresUserGesture = false
            allowFileAccess = false
            allowContentAccess = false
        }
        web.webChromeClient = object : WebChromeClient() {
            // JavaScript console -> logcat (adb logcat -s GyroGolfJS), so a page that fails to load shows why.
            override fun onConsoleMessage(m: android.webkit.ConsoleMessage): Boolean {
                Log.i("GyroGolfJS", "${m.messageLevel()} ${m.message()} (${m.sourceId()}:${m.lineNumber()})")
                return true
            }
        }
        web.webViewClient = object : WebViewClient() {
            override fun shouldInterceptRequest(view: WebView, request: WebResourceRequest): WebResourceResponse? {
                val url = request.url
                if (url.host != WebViewAssetLoader.DEFAULT_DOMAIN) return null
                return api.handle(url) ?: loader.shouldInterceptRequest(url)
            }

            override fun shouldOverrideUrlLoading(view: WebView, request: WebResourceRequest) =
                request.url.host != WebViewAssetLoader.DEFAULT_DOMAIN

            // A crashed or killed renderer must not take the app down: the owner rebuilds the page;
            // the native server keeps running and phones rejoin the same room.
            override fun onRenderProcessGone(view: WebView, detail: RenderProcessGoneDetail): Boolean {
                Log.w("GyroGolf", "WebView renderer gone (crashed=${detail.didCrash()}, priority=${detail.rendererPriorityAtExit()}); rebuilding")
                onRendererGone(view)
                return true
            }
        }
        web.addJavascriptInterface(bridge, "GyroNative")
        web.loadUrl("$ORIGIN/assets/$page")
        return web
    }

    /** JavaScript for window.__ggNative.<name>(args…). */
    fun hookJs(name: String, args: Array<out Any>): String {
        val list = args.joinToString(",") { if (it is String) JSONObject.quote(it) else it.toString() }
        return "window.__ggNative && window.__ggNative.$name && window.__ggNative.$name($list)"
    }
}
