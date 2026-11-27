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

    /** Frame stats from the page -> logcat (adb logcat -s GyroGolfPerf). Adds the app's memory use. */
    @JavascriptInterface
    fun logPerf(json: String) {
        val o = runCatching { JSONObject(json) }.getOrNull() ?: return
        val mi = android.os.Debug.MemoryInfo().also { android.os.Debug.getMemoryInfo(it) }
        // Same breakdown as `dumpsys meminfo` (TOTAL PSS includes graphics/GL memory).
        fun stat(k: String) = (mi.getMemoryStat(k)?.toLongOrNull() ?: 0L) / 1024
        o.put("pssMb", stat("summary.total-pss").takeIf { it > 0 } ?: (mi.totalPss / 1024L))
        o.put("graphicsMb", stat("summary.graphics"))
        o.put("javaHeapMb", stat("summary.java-heap"))
        o.put("nativeHeapMb", stat("summary.native-heap"))
        android.util.Log.i("GyroGolfPerf", o.toString())
    }

    /** Hardware facts for picking a graphics tier the TV can sustain. */
    @JavascriptInterface
    fun deviceInfo(): String {
        val am = activity.getSystemService(android.content.Context.ACTIVITY_SERVICE) as android.app.ActivityManager
        val mi = android.app.ActivityManager.MemoryInfo().also { am.getMemoryInfo(it) }
        return JSONObject()
            .put("totalRamMb", mi.totalMem / (1024 * 1024))
            .put("lowRamDevice", am.isLowRamDevice)
            .put("model", "${android.os.Build.MANUFACTURER} ${android.os.Build.MODEL}")
            .put("sdk", android.os.Build.VERSION.SDK_INT)
            .toString()
    }

    @JavascriptInterface
    fun exit() = activity.runOnUiThread { activity.finish() }
}
