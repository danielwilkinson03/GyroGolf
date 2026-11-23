package app.gyrogolf.tv

import android.webkit.JavascriptInterface
import org.json.JSONObject

/** window.GyroNative in the TV page. Only the bundled game is ever loaded, so this is not exposed to the web. */
class TvBridge(
    private val activity: MainActivity,
    private val server: GameServer,
    private val discovery: TvDiscovery,
    private val api: LocalApi,
) {
    @JavascriptInterface
    fun hostInfo(): String = JSONObject()
        .put("ip", TvDiscovery.lanAddress())
        .put("port", server.port)
        .put("version", BuildConfig.VERSION_NAME)
        .toString()

    /** The page (re)loaded: drop old phone sockets so they reconnect and rejoin this page. */
    @JavascriptInterface
    fun ready() = server.closeAll()

    @JavascriptInterface
    fun send(cid: Int, text: String) = server.send(cid, text)

    @JavascriptInterface
    fun close(cid: Int) = server.close(cid)

    @JavascriptInterface
    fun setRoom(code: String) = discovery.setRoom(code)

    @JavascriptInterface
    fun saveCourse(id: String, json: String, meta: String): String = api.saveCourse(id, json, meta)

    @JavascriptInterface
    fun deleteCourse(id: String): String = api.deleteCourse(id)

    @JavascriptInterface
    fun exit() = activity.runOnUiThread { activity.finish() }
}
