package app.gyrogolf.phone

import android.content.ContentValues
import android.content.Context
import android.os.Environment
import android.provider.MediaStore
import java.io.File

object Gallery {
    /**
     * Copies a video to Movies/GyroGolf, where the phone's gallery shows it. An app may add its own
     * files without asking. `confirm` has the last word, after the copying.
     */
    fun addVideo(context: Context, file: File, confirm: () -> Boolean) {
        val time = java.text.SimpleDateFormat("yyyy-MM-dd HH-mm-ss", java.util.Locale.ROOT).format(java.util.Date())
        val values = ContentValues().apply {
            put(MediaStore.MediaColumns.DISPLAY_NAME, "GyroGolf $time.mp4")
            put(MediaStore.MediaColumns.MIME_TYPE, "video/mp4")
            put(MediaStore.MediaColumns.RELATIVE_PATH, Environment.DIRECTORY_MOVIES + "/GyroGolf")
            put(MediaStore.MediaColumns.IS_PENDING, 1)
        }
        val resolver = context.contentResolver
        val entry = checkNotNull(resolver.insert(MediaStore.Video.Media.getContentUri(MediaStore.VOLUME_EXTERNAL_PRIMARY), values)) { "no gallery" }
        try {
            checkNotNull(resolver.openOutputStream(entry)).use { out -> file.inputStream().use { it.copyTo(out) } }
            if (confirm()) resolver.update(entry, ContentValues().apply { put(MediaStore.MediaColumns.IS_PENDING, 0) }, null, null) else resolver.delete(entry, null, null)
        } catch (e: Exception) {
            resolver.delete(entry, null, null)
            throw e
        }
    }
}
