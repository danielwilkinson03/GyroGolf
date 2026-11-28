package app.gyrogolf.common

import android.content.Context
import android.net.Uri
import android.util.Log
import android.webkit.WebResourceResponse
import org.json.JSONArray
import org.json.JSONObject
import java.io.ByteArrayInputStream
import java.io.File
import java.net.HttpURLConnection
import java.net.URL

/**
 * Same-origin endpoints the page fetches (intercepted from the WebView, never a real server):
 *   GET /api/courses       -> bundled + imported course list
 *   GET /api/courses/<id>  -> one course JSON (imported ones live in app storage)
 *   GET /proxy?url=…       -> allow-listed HTTPS fetch (OpenStreetMap, terrain tiles, Open-Meteo)
 */
/** [assetPrefix]: where the bundled courses live inside the APK assets ("" for the old apps, "core/" in the Godot app). */
class LocalApi(private val context: Context, private val userAgent: String, private val assetPrefix: String = "") {
    private val dir = File(context.filesDir, "courses").apply { mkdirs() }

    fun handle(url: Uri): WebResourceResponse? {
        val path = url.path ?: return null
        return try {
            when {
                path == "/api/courses" -> json(listCourses().toString())
                path.startsWith("/api/courses/") -> course(path.removePrefix("/api/courses/"))
                path == "/proxy" -> proxy(url.getQueryParameter("url") ?: "")
                else -> null
            }
        } catch (e: Exception) {
            Log.w(TAG, "api error $path", e)
            error(500, e.message ?: "error")
        }
    }

    private fun listCourses(): JSONArray {
        val out = JSONArray()
        dir.listFiles { f -> f.name.endsWith(".meta.json") }?.sortedBy { it.name }?.forEach {
            runCatching { out.put(JSONObject(it.readText())) }
        }
        val bundled = context.assets.open("${assetPrefix}courses/index.json").bufferedReader().use { JSONArray(it.readText()) }
        for (i in 0 until bundled.length()) out.put(bundled.get(i))
        return out
    }

    private fun course(id: String): WebResourceResponse {
        if (!ID.matches(id)) return error(400, "bad id")
        val f = File(dir, "$id.json")
        if (f.exists()) return WebResourceResponse("application/json", "utf-8", f.inputStream())
        return try {
            WebResourceResponse("application/json", "utf-8", context.assets.open("${assetPrefix}courses/$id.json"))
        } catch (e: Exception) {
            error(404, "not found")
        }
    }

    fun saveCourse(id: String, json: String, meta: String): String {
        if (!ID.matches(id)) return "Bad course id"
        return try {
            JSONObject(meta) // validate
            File(dir, "$id.json.tmp").apply { writeText(json); renameTo(File(dir, "$id.json")) }
            File(dir, "$id.meta.json").writeText(meta)
            "ok"
        } catch (e: Exception) {
            e.message ?: "Could not save"
        }
    }

    /** Courses imported on this device (not the bundled ones): metadata JSON objects. */
    fun savedMetas(): List<JSONObject> = dir.listFiles { f -> f.name.endsWith(".meta.json") }?.sortedBy { it.name }
        ?.mapNotNull { runCatching { JSONObject(it.readText()) }.getOrNull() } ?: emptyList()

    fun savedCourse(id: String): String? = if (ID.matches(id)) File(dir, "$id.json").takeIf { it.exists() }?.readText() else null

    fun hasCourse(id: String) = ID.matches(id) && File(dir, "$id.json").exists()

    fun deleteCourse(id: String): String {
        if (!ID.matches(id)) return "Bad course id"
        File(dir, "$id.json").delete()
        File(dir, "$id.meta.json").delete()
        return "ok"
    }

    private fun proxy(target: String): WebResourceResponse {
        val u = try { URL(target) } catch (e: Exception) { return error(400, "bad url") }
        if (u.protocol != "https" || ALLOW.none { (host, prefix) -> u.host == host && u.path.startsWith(prefix) }) {
            return error(403, "host not allowed")
        }
        val conn = (u.openConnection() as HttpURLConnection).apply {
            connectTimeout = 20_000
            readTimeout = 180_000
            setRequestProperty("User-Agent", userAgent)
        }
        val status = conn.responseCode
        val body = (if (status in 200..299) conn.inputStream else conn.errorStream)?.use { it.readBytes() } ?: ByteArray(0)
        val type = conn.contentType?.substringBefore(';') ?: "application/octet-stream"
        conn.disconnect()
        val code = if (status in 300..399) 502 else status
        return WebResourceResponse(type, null, code, reason(code), mapOf("Cache-Control" to "no-store"), ByteArrayInputStream(body))
    }

    private fun json(text: String) = WebResourceResponse("application/json", "utf-8", ByteArrayInputStream(text.toByteArray()))

    private fun error(code: Int, msg: String) = WebResourceResponse(
        "application/json", "utf-8", code, reason(code), emptyMap(),
        ByteArrayInputStream(JSONObject().put("error", msg).toString().toByteArray()),
    )

    private fun reason(code: Int) = if (code in 200..299) "OK" else "Error"

    companion object {
        private const val TAG = "GyroGolfApi"
        private val ID = Regex("^[A-Za-z0-9_-]{1,64}$")

        // Keep in sync with PROXY_ALLOW in shared/course.js.
        private val ALLOW = listOf(
            "overpass-api.de" to "/api/",
            "overpass.kumi.systems" to "/api/",
            "overpass.private.coffee" to "/api/",
            "nominatim.openstreetmap.org" to "/search",
            "s3.amazonaws.com" to "/elevation-tiles-prod/",
            "api.open-meteo.com" to "/v1/",
        )
    }
}
