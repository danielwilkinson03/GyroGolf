package app.gyrogolf.phone

import android.app.Activity
import android.content.ClipData
import android.content.Intent
import android.util.Log
import androidx.core.content.FileProvider
import java.io.File

object Sharing {
    private val TYPES = mapOf("json" to "application/json", "txt" to "text/plain", "png" to "image/png", "mp4" to "video/mp4")

    /** Opens Android's share sheet with one of the app's own files. Uses the provider Godot ships with. */
    fun share(activity: Activity, path: String): Boolean = try {
        val uri = FileProvider.getUriForFile(activity, "${activity.packageName}.fileprovider", File(path))
        val send = Intent(Intent.ACTION_SEND)
            .setType(TYPES[File(path).extension] ?: "application/octet-stream")
            .putExtra(Intent.EXTRA_STREAM, uri)
            .addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
        // The share sheet's own preview may read the file only if it is in the clip data too.
        send.clipData = ClipData.newRawUri(null, uri)
        activity.startActivity(Intent.createChooser(send, null))
        true
    } catch (e: Exception) {
        Log.e("GyroGolf", "share failed", e)
        false
    }
}
