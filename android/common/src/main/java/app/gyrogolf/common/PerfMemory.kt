package app.gyrogolf.common

import android.app.ActivityManager
import android.content.Context
import android.os.Debug
import android.os.Process
import android.os.SystemClock
import org.json.JSONObject

/**
 * Memory figures that match `dumpsys meminfo <package>` (TOTAL PSS includes GPU/GL memory).
 * Debug.getMemoryInfo() inside the app can't read the GPU tracker, so graphics read 0 and the total
 * was about half of dumpsys. ActivityManager.getProcessMemoryInfo goes through the system, which can;
 * Android rate-limits it for apps, so it's sampled at most every 60 s and the last value is reused.
 */
class PerfMemory(context: Context) {
    private val am = context.getSystemService(Context.ACTIVITY_SERVICE) as ActivityManager
    private var last: Debug.MemoryInfo? = null
    private var lastAt = 0L

    fun addTo(o: JSONObject) {
        val now = SystemClock.elapsedRealtime()
        if (last == null || now - lastAt > 60_000) {
            last = runCatching { am.getProcessMemoryInfo(intArrayOf(Process.myPid())).firstOrNull() }.getOrNull()
            lastAt = now
        }
        val mi = last ?: Debug.MemoryInfo().also { Debug.getMemoryInfo(it) }
        fun stat(k: String) = (mi.getMemoryStat(k)?.toLongOrNull() ?: 0L) / 1024
        o.put("pssMb", stat("summary.total-pss").takeIf { it > 0 } ?: (mi.totalPss / 1024L))
        o.put("graphicsMb", stat("summary.graphics"))
        o.put("javaHeapMb", stat("summary.java-heap"))
        o.put("nativeHeapMb", stat("summary.native-heap"))
        o.put("memAgeS", (now - lastAt) / 1000)
        // The WebView renderer is a separate process; its memory is listed under the
        // `sandboxed_process` / `webview_service` entries in `dumpsys meminfo`, not here.
    }
}
