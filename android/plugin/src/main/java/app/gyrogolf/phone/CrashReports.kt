package app.gyrogolf.phone

import android.app.ActivityManager
import android.app.ApplicationExitInfo
import android.content.Context
import android.os.Build
import java.io.File
import java.util.Date

/** Why the app stopped the last few times. A crash can't write to the game's own log. */
object CrashReports {
    private const val MAX_TRACE = 20_000
    private val readable = Regex("[\\x20-\\x7e\\n\\t]{4,}")

    private fun javaCrashFile(context: Context) = File(context.filesDir, "java-crash.txt")

    /** Android's own report leaves out Kotlin and Java stack traces, so keep the last one. */
    fun install(context: Context) {
        val file = javaCrashFile(context)
        val next = Thread.getDefaultUncaughtExceptionHandler()
        Thread.setDefaultUncaughtExceptionHandler { thread, error ->
            runCatching { file.writeText("${Date()} on ${thread.name}\n${error.stackTraceToString().take(MAX_TRACE)}\n") }
            next?.uncaughtException(thread, error)
        }
    }

    fun read(context: Context): String = buildString {
        val javaCrash = javaCrashFile(context)
        if (javaCrash.exists()) append("Last Java crash: ").append(javaCrash.readText()).append('\n')
        if (Build.VERSION.SDK_INT < 30) return@buildString
        val activities = context.getSystemService(ActivityManager::class.java)
        for (exit in activities.getHistoricalProcessExitReasons(null, 0, 5)) {
            append("${Date(exit.timestamp)}: ${reasonName(exit.reason)}, ${exit.description ?: "no details"}\n")
            // Text for a freeze, a binary report for a native crash: the readable parts name the functions.
            val trace = runCatching { exit.traceInputStream?.use { it.readBytes() } }.getOrNull() ?: continue
            append(readable.findAll(String(trace, Charsets.ISO_8859_1)).joinToString("\n") { it.value }.take(MAX_TRACE))
            append('\n')
        }
    }

    private fun reasonName(reason: Int) = when (reason) {
        ApplicationExitInfo.REASON_ANR -> "froze"
        ApplicationExitInfo.REASON_CRASH -> "crashed (Java)"
        ApplicationExitInfo.REASON_CRASH_NATIVE -> "crashed (native)"
        ApplicationExitInfo.REASON_LOW_MEMORY -> "ran out of memory"
        ApplicationExitInfo.REASON_USER_REQUESTED, ApplicationExitInfo.REASON_USER_STOPPED -> "closed by the player"
        else -> "ended, reason $reason"
    }
}
