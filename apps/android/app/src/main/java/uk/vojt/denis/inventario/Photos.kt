package uk.vojt.denis.inventario

import android.content.Context
import android.graphics.Bitmap
import android.net.ConnectivityManager
import android.util.LruCache
import androidx.compose.runtime.*
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.delay
import kotlinx.coroutines.sync.Semaphore
import kotlinx.coroutines.sync.withPermit
import kotlinx.coroutines.withContext
import java.io.File

internal fun String.asFileName() = filter { it.isLetterOrDigit() || it == '-' }

/** Loads the pictures of the open inventory. */
internal val LocalPhotos = staticCompositionLocalOf<Photos?> { null }

internal fun mediaDirectory(context: Context) = File(context.cacheDir, "media")

/**
 * Pictures and files of one inventory. A stored file never changes on the server, so its ID and size
 * identify a copy in memory and on disk. The directory belongs to one signed-in account.
 */
internal class Photos(
    private val context: Context, private val connection: Connection, private val group: String, account: String,
) {
    private val directory = File(mediaDirectory(context), account).apply { mkdirs() }
    private val downloads = Semaphore(4)
    private val memory = object : LruCache<String, Bitmap>((Runtime.getRuntime().maxMemory() / 6).toInt()) {
        override fun sizeOf(key: String, value: Bitmap): Int = value.byteCount
    }

    private fun CoverSize.key(id: String) = "${id.asFileName()}-${name.lowercase()}"

    /** The best copy already in memory, so that a screen has a picture in its first frame. */
    fun cached(fileId: String, size: CoverSize): Bitmap? =
        memory.get(size.key(fileId)) ?: CoverSize.entries.reversed().firstNotNullOfOrNull { memory.get(it.key(fileId)) }

    @Composable
    fun rememberCover(cover: ItemCover?, size: CoverSize): Bitmap? = rememberPicture(cover?.fileId, size) { file ->
        connection.downloadCover(group, cover!!, size) { response -> response.savePreview(file) }
    }

    @Composable
    fun rememberPreview(attachment: Attachment, size: CoverSize): Bitmap? =
        rememberPicture(attachment.id.takeIf { attachment.isPhoto }, size) { file ->
            connection.download(group, attachment, thumbnail = true, wide = size == CoverSize.Detail) { response ->
                response.savePreview(file)
            }
        }

    @Composable
    private fun rememberPicture(id: String?, size: CoverSize, download: suspend (File) -> Unit): Bitmap? {
        val picture = remember(this, id, size) { mutableStateOf(id?.let { cached(it, size) }) }
        LaunchedEffect(this, id, size) {
            if (id == null || memory.get(size.key(id)) != null) return@LaunchedEffect
            attempt({}) {
                // The server returns a placeholder while it generates the requested size.
                for (backoff in listOf(0L, 600L, 1600L, 3500L)) {
                    delay(backoff)
                    val bitmap = preview(size.key(id), size.targetPixels, download) ?: continue
                    memory.put(size.key(id), bitmap)
                    picture.value = bitmap
                    break
                }
            }
        }
        return picture.value
    }

    private suspend fun preview(key: String, side: Int, download: suspend (File) -> Unit): Bitmap? =
        withContext(Dispatchers.IO) {
            val stored = File(directory, key)
            if (!stored.isFile) downloads.withPermit { store(stored, download) }
            if (stored.isFile) decodePhoto(stored, side) ?: null.also { stored.delete() } else null
        }

    /** The cover for a document that is put together in the background. */
    suspend fun cover(cover: ItemCover, size: CoverSize): Bitmap? = preview(size.key(cover.fileId), size.targetPixels) { file ->
        connection.downloadCover(group, cover, size) { response -> response.savePreview(file) }
    }

    /** The complete file, downloaded once. */
    suspend fun original(attachment: Attachment): File = withContext(Dispatchers.IO) {
        val stored = File(directory, "${attachment.id.asFileName()}-original")
        if (!stored.isFile) store(stored) { file ->
            connection.download(group, attachment, thumbnail = false) { response ->
                file.outputStream().use { sink -> response.body.byteStream().copyTo(sink) }
            }
        }
        if (!stored.isFile) throw AppError(Failure.Missing)
        stored.setLastModified(System.currentTimeMillis())
        stored
    }

    /** The photo at up to [side] pixels, decoded from the original file. */
    @Composable
    fun rememberOriginal(attachment: Attachment, wanted: Boolean, side: Int, failed: (Failure) -> Unit = {}): Bitmap? {
        val picture = remember(this, attachment.id, side) { mutableStateOf<Bitmap?>(null) }
        LaunchedEffect(this, attachment.id, side, wanted) {
            if (!wanted || picture.value != null) return@LaunchedEffect
            attempt(failed) {
                val file = original(attachment)
                picture.value = withContext(Dispatchers.IO) { decodePhoto(file, side) } ?: throw AppError(Failure.Unexpected)
            }
        }
        return picture.value
    }

    fun originalIsCheap(): Boolean =
        context.getSystemService(ConnectivityManager::class.java)?.isActiveNetworkMetered == false

    private suspend fun store(target: File, download: suspend (File) -> Unit) {
        val partial = File.createTempFile("part-", ".tmp", directory)
        try {
            download(partial)
            if (partial.length() > 0L) partial.renameTo(target)
        } finally { partial.delete() }
    }

    /** Drops the files opened longest ago once the cache outgrows its limit. */
    suspend fun trim() = withContext(Dispatchers.IO) {
        var total = 0L
        directory.listFiles().orEmpty().sortedByDescending(File::lastModified).forEach { file ->
            total += file.length()
            if (total > 300L * 1024 * 1024) file.delete()
        }
    }
}

private fun okhttp3.Response.savePreview(file: File) {
    val type = body.contentType()
    if (type?.type != "image" || type.subtype != "jpeg") return
    val limit = 6L * 1024 * 1024
    if (body.contentLength() > limit) throw AppError(Failure.TooLarge)
    body.byteStream().use { input ->
        file.outputStream().use { output ->
            val buffer = ByteArray(8192)
            var remaining = limit
            while (true) {
                val count = input.read(buffer)
                if (count < 0) break
                remaining -= count
                if (remaining < 0) throw AppError(Failure.TooLarge)
                output.write(buffer, 0, count)
            }
        }
    }
}
