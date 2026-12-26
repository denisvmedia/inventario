package uk.vojt.denis.inventario

import android.content.ActivityNotFoundException
import android.content.Context
import android.content.Intent
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.ImageDecoder
import android.graphics.Matrix
import android.net.Uri
import android.os.Build
import android.provider.OpenableColumns
import android.webkit.MimeTypeMap
import androidx.core.content.FileProvider
import androidx.exifinterface.media.ExifInterface
import com.google.zxing.BinaryBitmap
import com.google.zxing.DecodeHintType
import com.google.zxing.RGBLuminanceSource
import com.google.zxing.common.HybridBinarizer
import com.google.zxing.qrcode.QRCodeReader
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import java.io.File

/** A file on this device that waits for its upload. */
internal data class StagedFile(val file: File, val title: String, val mime: String, val document: Boolean = false) {
    val isPhoto get() = mime.startsWith("image/")
    /** A photo of a receipt or a manual belongs to the documents. */
    val isPicture get() = isPhoto && !document
}

internal const val SCAN_FILE_LIMIT = 10L * 1024 * 1024
internal const val SCAN_PHOTO_COUNT = 5
private val scanTypes = setOf("image/jpeg", "image/png", "image/webp", "image/heic", "image/heif", "application/pdf")

internal fun StagedFile.canScan() = mime in scanTypes

internal fun captureDirectory(context: Context, scope: String) =
    File(context.filesDir, "capture/$scope").apply { mkdirs() }

internal fun localUri(context: Context, file: File): Uri =
    FileProvider.getUriForFile(context, "${context.packageName}.files", file)

internal fun defaultPhotoName(context: Context, mime: String): String {
    val extension = MimeTypeMap.getSingleton().getExtensionFromMimeType(mime) ?: "jpg"
    return "${context.getString(R.string.photo_file_name)}.$extension"
}

/** Stages what can be added of [uris]. [failed] learns why another one cannot. */
internal suspend fun stageFiles(context: Context, scope: String, uris: List<Uri>, asPhoto: Boolean, failed: (Failure) -> Unit): List<StagedFile> =
    uris.mapNotNull { uri ->
        var staged: StagedFile? = null
        attempt(failed) { staged = stageFile(context, captureDirectory(context, scope), uri, asPhoto) }
        staged
    }

private const val NAME_LIMIT = 200
private val fileExtension = Regex("""\.[A-Za-z0-9]{1,10}\z""")

/** At most [limit] code points of a file name. What goes is the end of the name before the extension, by which other apps know the type. */
private fun String.shortFileName(limit: Int): String {
    val extension = fileExtension.find(this)?.value.orEmpty()
    return removeSuffix(extension).takeRunes(limit - extension.length) + extension
}

/** The name of the photo [name] as a JPEG. */
internal fun jpegName(name: String): String = "${name.replace(fileExtension, "")}.jpg".shortFileName(NAME_LIMIT)

/** The name of a file on the server when another app calls it [display]. [photo] and [document] are the names for a file without one. */
internal fun stagedName(display: String, asPhoto: Boolean, photo: String, document: String): String {
    val name = display.substringAfterLast('/').substringAfterLast('\\').filterNot(Char::isISOControl).shortFileName(NAME_LIMIT)
    // Some Photo Picker providers expose a numeric media ID as the display name.
    return if (asPhoto && name.substringBeforeLast('.').all(Char::isDigit)) photo else name.ifBlank { document }
}

/** Copies a file that another app offers into [folder], and converts a photo that the server would refuse. */
internal suspend fun stageFile(context: Context, folder: File, uri: Uri, asPhoto: Boolean): StagedFile {
    val copy = copyFile(context, folder, uri, asPhoto)
    val staged = try { copy.forServer(context) } catch (error: Exception) { copy.file.delete(); throw error }
    if (staged !== copy) copy.file.delete()
    return staged
}

/** Copies a file that another app offers into [folder]. The access to the original ends with the screen that asked for it. */
private suspend fun copyFile(context: Context, folder: File, uri: Uri, asPhoto: Boolean): StagedFile = withContext(Dispatchers.IO) {
    val mime = context.contentResolver.getType(uri) ?: "application/octet-stream"
    val display = context.contentResolver.query(uri, arrayOf(OpenableColumns.DISPLAY_NAME), null, null, null)
        ?.use { cursor -> if (cursor.moveToFirst()) cursor.getString(0) else null }.orEmpty()
    val name = stagedName(display, asPhoto, defaultPhotoName(context, mime), context.getString(R.string.document_file_name))
    val local = File.createTempFile("upload-", ".asset", folder)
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

/** Decodes a picture upright, with its longer side close to [side] pixels. */
internal fun decodePhoto(file: File, side: Int): Bitmap? = runCatching {
    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
        ImageDecoder.decodeBitmap(ImageDecoder.createSource(file)) { decoder, info, _ ->
            val longest = maxOf(info.size.width, info.size.height)
            decoder.allocator = ImageDecoder.ALLOCATOR_SOFTWARE
            if (longest > side) decoder.setTargetSize(
                (info.size.width.toLong() * side / longest).toInt().coerceAtLeast(1),
                (info.size.height.toLong() * side / longest).toInt().coerceAtLeast(1),
            )
        }
    } else {
        val size = BitmapFactory.Options().apply { inJustDecodeBounds = true }
        BitmapFactory.decodeFile(file.path, size)
        var sample = 1
        while (maxOf(size.outWidth, size.outHeight) / sample > side * 2) sample *= 2
        val bitmap = BitmapFactory.decodeFile(file.path, BitmapFactory.Options().apply { inSampleSize = sample })
        val degrees = when (ExifInterface(file.path).getAttributeInt(ExifInterface.TAG_ORIENTATION, 0)) {
            ExifInterface.ORIENTATION_ROTATE_90 -> 90f
            ExifInterface.ORIENTATION_ROTATE_180 -> 180f
            ExifInterface.ORIENTATION_ROTATE_270 -> 270f
            else -> 0f
        }
        if (degrees == 0f) bitmap
        else Bitmap.createBitmap(bitmap, 0, 0, bitmap.width, bitmap.height, Matrix().apply { postRotate(degrees) }, true)
    }
}.getOrNull()

/** Smaller upright copies for recognition; the originals are uploaded with the item. */
internal suspend fun scanCopies(context: Context, files: List<StagedFile>): List<StagedFile> = withContext(Dispatchers.IO) {
    files.filter(StagedFile::canScan).take(SCAN_PHOTO_COUNT).map { staged ->
        val photo = if (staged.isPhoto) decodePhoto(staged.file, 2048) else null
        if (photo == null) {
            if (staged.file.length() > SCAN_FILE_LIMIT) throw AppError(Failure.TooLarge)
            return@map staged
        }
        val copy = File.createTempFile("scan-", ".jpg", context.cacheDir)
        copy.outputStream().use { photo.compress(Bitmap.CompressFormat.JPEG, 88, it) }
        photo.recycle()
        StagedFile(copy, staged.title.substringBeforeLast('.') + ".jpg", "image/jpeg")
    }
}

internal suspend fun readQr(context: Context, scope: String, uri: Uri): String = withContext(Dispatchers.IO) {
    val staged = copyFile(context, captureDirectory(context, scope), uri, asPhoto = false)
    try {
        val map = decodePhoto(staged.file, 1400) ?: throw AppError(Failure.Label)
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

internal fun Attachment.fileName(): String = fileName(MimeTypeMap.getSingleton().getExtensionFromMimeType(mime))

/** The title as a name for a file whose type has this [extension]. */
internal fun Attachment.fileName(extension: String?): String {
    val name = title.replace(Regex("""[\\/:*?"<>|\p{Cntrl}]"""), " ").trim().ifBlank { id }
    return if (extension == null || name.endsWith(".$extension", ignoreCase = true) || extension == "jpg" &&
        name.endsWith(".jpeg", ignoreCase = true)) name else "$name.$extension"
}

/** Hands a copy with a readable name to another app. */
private suspend fun sharedCopy(context: Context, source: File, attachment: Attachment): Uri = withContext(Dispatchers.IO) {
    val directory = File(context.cacheDir, "opened/${attachment.id.asFileName()}").apply { mkdirs() }
    localUri(context, source.copyTo(File(directory, attachment.fileName()), overwrite = true))
}

internal suspend fun shareFile(context: Context, source: File, attachment: Attachment) {
    val uri = sharedCopy(context, source, attachment)
    val type = attachment.mime.ifBlank { "application/octet-stream" }
    context.startActivity(Intent.createChooser(Intent(Intent.ACTION_SEND).apply {
        setType(type)
        putExtra(Intent.EXTRA_STREAM, uri)
        clipData = android.content.ClipData.newRawUri(attachment.title, uri)
        addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
    }, null))
}

internal suspend fun openElsewhere(context: Context, source: File, attachment: Attachment) {
    val uri = sharedCopy(context, source, attachment)
    try {
        context.startActivity(Intent(Intent.ACTION_VIEW).apply {
            setDataAndType(uri, attachment.mime.ifBlank { "application/octet-stream" })
            addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
        })
    } catch (_: ActivityNotFoundException) {
        throw AppError(Failure.Missing)
    }
}
