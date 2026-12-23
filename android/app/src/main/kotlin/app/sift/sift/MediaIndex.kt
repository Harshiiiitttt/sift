package app.sift.sift

import android.content.Context
import android.os.Build
import android.provider.MediaStore
import android.provider.MediaStore.MediaColumns as M

// All queries run on MainActivity's worker, never on the platform thread.
class MediaIndex(private val context: Context) {
    private val uri = MediaStore.Files.getContentUri("external")
    private val visible = "media_type IN (1,3)" +
        (if (Build.VERSION.SDK_INT >= 29) " AND is_pending=0" else "") +
        (if (Build.VERSION.SDK_INT >= 30) " AND is_trashed=0" else "")

    // Volumes can be mounted or rebuilt independently. A generation is only
    // meaningful together with the database version and the permission scope.
    fun token(): String? {
        if (Build.VERSION.SDK_INT < 30) return null
        if (Build.VERSION.SDK_INT >= 33 &&
            (context.checkSelfPermission("android.permission.READ_MEDIA_IMAGES") != 0 ||
             context.checkSelfPermission("android.permission.READ_MEDIA_VIDEO") != 0)) return null
        return MediaStore.getExternalVolumeNames(context).sorted().joinToString("|") {
            "$it:${MediaStore.getVersion(context,it)}:${MediaStore.getGeneration(context,it)}"
        }
    }

    fun inventory(): LongArray {
        val modern = Build.VERSION.SDK_INT >= 30
        val columns = mutableListOf(M._ID, M.DATE_MODIFIED, M.SIZE, M.DATE_ADDED)
        if (modern) columns.add(M.GENERATION_MODIFIED)
        if (Build.VERSION.SDK_INT >= 29) columns.add(M.DATE_TAKEN)
        val cursor = checkNotNull(context.contentResolver.query(uri, columns.toTypedArray(), visible, null, null))
        return cursor.use { c ->
            val taken = c.getColumnIndex(M.DATE_TAKEN)
            val rows = ArrayList<LongArray>(c.count)
            while (c.moveToNext()) {
                val date = if (taken >= 0) c.getLong(taken) / 1000 else 0L
                rows.add(longArrayOf(c.getLong(0), c.getLong(1), c.getLong(2),
                    if (modern) c.getLong(4) else 0L, if (date > 0) date else c.getLong(3)))
            }
            rows.sortWith(compareByDescending<LongArray> { it[4] }.thenByDescending { it[0] })
            LongArray(rows.size * 4) { i -> rows[i / 4][i % 4] }
        }
    }

    fun details(ids: List<String>): List<List<Any?>> {
        if (ids.isEmpty()) return emptyList()
        val columns = mutableListOf(M._ID, "media_type", M.WIDTH, M.HEIGHT, "duration",
            "orientation", M.DISPLAY_NAME, M.DATE_ADDED, M.DATE_MODIFIED, M.MIME_TYPE, M.SIZE)
        if (Build.VERSION.SDK_INT >= 29) columns.addAll(listOf(M.DATE_TAKEN, M.RELATIVE_PATH))
        val filter = "$visible AND _id IN (${ids.joinToString(",") { "?" }})"
        val cursor = checkNotNull(context.contentResolver.query(uri, columns.toTypedArray(), filter, ids.toTypedArray(), null))
        return cursor.use { c ->
            val data = ArrayList<List<Any?>>(c.count)
            val modern = Build.VERSION.SDK_INT >= 29
            while (c.moveToNext()) {
                val date = if (modern) c.getLong(11) / 1000 else 0L
                data.add(listOf(c.getString(0), if (c.getInt(1) == 3) 2 else 1,
                    c.getInt(2), c.getInt(3), c.getLong(4) / 1000, c.getInt(5), c.getString(6),
                    if (date > 0) date else c.getLong(7), c.getLong(8), c.getString(9),
                    c.getLong(10), if (modern) c.getString(12) else null))
            }
            data
        }
    }
}
