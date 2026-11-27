package app.gyrogolf.common

import android.app.ActivityManager
import android.content.Context
import android.os.Build
import android.webkit.JavascriptInterface
import org.json.JSONObject

/** What a game page's host app provides beyond the shared server/API/discovery. */
interface GameHost {
    val context: Context
    val versionName: String
    /** Extra facts for the page's graphics tier choice (e.g. "role": "phone-host"). */
    fun deviceExtras(o: JSONObject) {}
    /** Extra perf fields (e.g. stream + thermal stats) before the line is logged. */
    fun perfExtras(o: JSONObject) {}
    fun onRoom(code: String) {}
    fun exit()
}

/**
 * window.GyroNative in the game (display) page, on the TV and on a phone host. Only the bundled
 * game is ever loaded, so this is not exposed to the web.
 */
class GameBridge(
    private val host: GameHost,
    private val server: GameServer,
    private val advertiser: Advertiser,
    private val api: LocalApi,
) {
    private val memory = PerfMemory(host.context)

    @JavascriptInterface
    fun hostInfo(): String = JSONObject()
        .put("ip", Advertiser.lanAddress())
        .put("port", server.port)
        .put("version", host.versionName)
        .toString()

    /** The page (re)loaded: drop old phone sockets so they reconnect and rejoin this page. */
    @JavascriptInterface
    fun ready() = server.closeAll()

    @JavascriptInterface
    fun send(cid: Int, text: String) = server.send(cid, text)

    @JavascriptInterface
    fun close(cid: Int) = server.close(cid)

    @JavascriptInterface
    fun setRoom(code: String) {
        advertiser.setRoom(code)
        host.onRoom(code)
    }

    @JavascriptInterface
    fun saveCourse(id: String, json: String, meta: String): String = api.saveCourse(id, json, meta)

    @JavascriptInterface
    fun deleteCourse(id: String): String = api.deleteCourse(id)

    /** Frame stats from the page -> logcat (adb logcat -s GyroGolfPerf), plus memory as dumpsys shows it. */
    @JavascriptInterface
    fun logPerf(json: String) {
        val o = runCatching { JSONObject(json) }.getOrNull() ?: return
        memory.addTo(o)
        host.perfExtras(o)
        android.util.Log.i("GyroGolfPerf", o.toString())
    }

    /** Hardware facts for picking a graphics tier the device can sustain. */
    @JavascriptInterface
    fun deviceInfo(): String {
        val am = host.context.getSystemService(Context.ACTIVITY_SERVICE) as ActivityManager
        val mi = ActivityManager.MemoryInfo().also { am.getMemoryInfo(it) }
        val o = JSONObject()
            .put("totalRamMb", mi.totalMem / (1024 * 1024))
            .put("lowRamDevice", am.isLowRamDevice)
            .put("model", "${Build.MANUFACTURER} ${Build.MODEL}")
            .put("sdk", Build.VERSION.SDK_INT)
        host.deviceExtras(o)
        return o.toString()
    }

    @JavascriptInterface
    fun exit() = host.exit()
}
