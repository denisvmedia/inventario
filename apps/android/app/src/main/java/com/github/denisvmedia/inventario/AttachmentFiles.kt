package com.github.denisvmedia.inventario

import android.content.Context
import android.content.Intent
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.net.Uri
import android.provider.OpenableColumns
import android.webkit.MimeTypeMap
import androidx.core.content.FileProvider
import com.google.zxing.BinaryBitmap
import com.google.zxing.DecodeHintType
import com.google.zxing.RGBLuminanceSource
import com.google.zxing.common.HybridBinarizer
import com.google.zxing.qrcode.QRCodeReader
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import java.io.File

internal data class StagedFile(val file: File, val title: String, val mime: String)

internal fun captureDirectory(context: Context, scope: String) =
    File(context.filesDir, "capture/$scope").apply { mkdirs() }

internal fun localUri(context: Context, file: File): Uri =
    FileProvider.getUriForFile(context, "${context.packageName}.files", file)

internal fun defaultPhotoName(context: Context, mime: String): String {
    val extension = MimeTypeMap.getSingleton().getExtensionFromMimeType(mime) ?: "jpg"
    return "${context.getString(R.string.photo_file_name)}.$extension"
}

internal suspend fun stageFile(
    context: Context, scope: String, uri: Uri, asPhoto: Boolean = false,
): StagedFile = withContext(Dispatchers.IO) {
    val mime = context.contentResolver.getType(uri) ?: "application/octet-stream"
    val display = context.contentResolver.query(uri, arrayOf(OpenableColumns.DISPLAY_NAME), null, null, null)
        ?.use { cursor -> if (cursor.moveToFirst()) cursor.getString(0) else null }
        ?.substringAfterLast('/')?.substringAfterLast('\\')?.filterNot(Char::isISOControl)?.takeRunes(200).orEmpty()
    // Some Photo Picker providers expose a numeric media ID as the display name.
    val name = if (asPhoto && display.substringBeforeLast('.').all(Char::isDigit)) defaultPhotoName(context, mime)
    else display.ifBlank { context.getString(R.string.document_file_name) }
    val local = File.createTempFile("upload-", ".asset", captureDirectory(context, scope))
    try {
        context.contentResolver.openInputStream(uri)?.use { source ->
            local.outputStream().use { sink -> source.copyTo(sink) }
        } ?: throw AppError(Failure.Storage)
        if (local.length() == 0L) throw AppError(Failure.InvalidFields)
        StagedFile(local, name, mime)
    } catch (error: Exception) {
        local.delete()
        throw error
    }
}

private fun decodeBounded(file: File, side: Int): Bitmap? {
    val size = BitmapFactory.Options().apply { inJustDecodeBounds = true }
    BitmapFactory.decodeFile(file.path, size)
    if (size.outWidth <= 0 || size.outHeight <= 0) return null
    var sample = 1
    while (maxOf(size.outWidth, size.outHeight) / sample > side * 2) sample *= 2
    return BitmapFactory.decodeFile(file.path, BitmapFactory.Options().apply { inSampleSize = sample })
}

internal suspend fun readQr(context: Context, scope: String, uri: Uri): String = withContext(Dispatchers.IO) {
    val staged = stageFile(context, scope, uri)
    try {
        val map = decodeBounded(staged.file, 1000) ?: throw AppError(Failure.Label)
        try {
            val pixels = IntArray(map.width * map.height)
            map.getPixels(pixels, 0, map.width, 0, 0, map.width, map.height)
            val luminance = RGBLuminanceSource(map.width, map.height, pixels)
            QRCodeReader().decode(BinaryBitmap(HybridBinarizer(luminance)), mapOf(DecodeHintType.TRY_HARDER to true)).text
        } catch (_: com.google.zxing.ReaderException) {
            throw AppError(Failure.Label)
        } finally {
            map.recycle()
        }
    } finally { staged.file.delete() }
}

internal suspend fun thumbnail(context: Context, connection: Connection, group: String, attachment: Attachment): Bitmap? =
    loadPreview(context, 180) { file ->
        connection.download(group, attachment.id, thumbnail = true) { response -> writePreview(response, file) }
    }

internal suspend fun coverBitmap(
    context: Context, connection: Connection, group: String, cover: ItemCover, large: Boolean,
): Bitmap? = loadPreview(context, if (large) 680 else 180) { file ->
    connection.downloadCover(group, cover, large) { response ->
        // The server returns a temporary GIF while it generates the requested JPEG.
        val type = response.body.contentType()
        if (type?.type == "image" && type.subtype == "jpeg") writePreview(response, file)
    }
}

private suspend fun loadPreview(context: Context, side: Int, download: suspend (File) -> Unit): Bitmap? =
    withContext(Dispatchers.IO) {
        val local = File.createTempFile("preview-", ".image", context.cacheDir)
        try {
            download(local)
            if (local.length() == 0L) null else decodeBounded(local, side)
        } finally { local.delete() }
    }

private fun writePreview(response: okhttp3.Response, file: File) {
    val limit = 6L * 1024 * 1024
    if (response.body.contentLength() > limit) throw AppError(Failure.TooLarge)
    response.body.byteStream().use { input ->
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

internal suspend fun openFile(context: Context, connection: Connection, group: String, attachment: Attachment) {
    val directory = File(context.cacheDir, "opened").apply { mkdirs() }
    val extension = attachment.mime.substringAfterLast('/').filter { it.isLetterOrDigit() }.take(12)
    val file = File.createTempFile("document-", ".${extension.ifBlank { "bin" }}", directory)
    try {
        connection.download(group, attachment.id, thumbnail = false) { response ->
            file.outputStream().use { sink -> response.body.byteStream().copyTo(sink) }
        }
        context.startActivity(Intent(Intent.ACTION_VIEW).apply {
            setDataAndType(localUri(context, file), attachment.mime.ifBlank { "application/octet-stream" })
            addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
        })
    } catch (error: android.content.ActivityNotFoundException) {
        file.delete()
        throw AppError(Failure.Missing)
    } catch (error: Exception) {
        file.delete()
        throw error
    }
}
