package uk.vojt.denis.inventario

import android.app.ActivityManager
import android.content.Context
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.Canvas
import android.graphics.Color
import androidx.core.graphics.createBitmap
import androidx.exifinterface.media.ExifInterface
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import kotlinx.coroutines.withContext
import java.io.File

/** The brands of HEIF and AVIF files. Another app does not always name the type of such a photo. */
private val heifBrands = setOf("heic", "heix", "heim", "heis", "hevc", "hevx", "hevm", "hevs", "mif1", "mif2", "msf1", "avif", "avis")

/**
 * Whether the server refuses the picture in a file that begins with [head]. It takes JPEG, PNG, GIF, and WebP, and goes by the content,
 * because a name can be wrong. False for a file without a picture. [mime] is the type that another app gives the file.
 */
internal fun isRefusedPicture(head: ByteArray, mime: String): Boolean {
    val text = head.toString(Charsets.ISO_8859_1)
    val taken = text.startsWith("\u00FF\u00D8\u00FF") || text.startsWith("\u0089PNG") || text.startsWith("GIF8") ||
        text.startsWith("RIFF") && text.startsWith("WEBP", 8)
    // Another app can call a document a photo.
    val document = text.startsWith("%PDF") || text.startsWith("PK\u0003\u0004")
    val heif = text.startsWith("ftyp", 4) && text.drop(8).take(4) in heifBrands
    // A text can begin with these two letters, too, but it has no zeros.
    val bitmap = text.startsWith("BM") && text.drop(6).take(4) == "\u0000".repeat(4)
    return !taken && !document && (mime.startsWith("image/") || heif || bitmap)
}

/** The bytes of memory that the app in front can have in any case, because Android ends other apps for it. */
private const val LEAST_MEMORY = 250_000_000L

/**
 * By how much the sides of a photo with this many [pixels] are divided, so that converting it fits into the [free] bytes of memory. Null when
 * it does not fit at all. The decoder holds the whole photo, and the picture that it fills comes on top, both with 4 bytes for a pixel.
 */
internal fun shrinking(pixels: Long, free: Long): Int? =
    listOf(1, 2, 4).firstOrNull { pixels * 4 + pixels * 4 / (it * it) <= maxOf(free, LEAST_MEMORY) }

/** One photo at a time, because a large one takes more than a gigabyte of memory. */
private val converting = Mutex()

/**
 * This file in a format that the server takes. A photo in another one, such as HEIC, becomes a JPEG in a new file beside this one. It is
 * upright and has the same size, unless the memory of the device is too small for that.
 */
internal suspend fun StagedFile.forServer(context: Context): StagedFile {
    var jpeg: File? = null
    try {
        return withContext(Dispatchers.IO) {
            val head = ByteArray(12)
            file.inputStream().use { it.read(head) }
            if (!isRefusedPicture(head, mime)) return@withContext this@forServer
            val picture = File.createTempFile("photo-", ".asset", file.parentFile).also { jpeg = it }
            converting.withLock { writeJpeg(context, file, picture) }
            StagedFile(picture, jpegName(title), "image/jpeg", document)
        }
    } catch (error: Throwable) {
        // A cancellation can also come when the photo is ready and nobody has it yet.
        jpeg?.delete()
        throw error
    }
}

private fun writeJpeg(context: Context, photo: File, jpeg: File) {
    val size = BitmapFactory.Options().apply { inJustDecodeBounds = true }
    BitmapFactory.decodeFile(photo.path, size)
    val memory = ActivityManager.MemoryInfo().also(context.getSystemService(ActivityManager::class.java)::getMemoryInfo)
    val divisor = shrinking(size.outWidth.toLong() * size.outHeight, memory.availMem - memory.threshold).takeIf { size.outWidth > 0 }
    // Without enough memory there is an error and no exception.
    val picture = runCatching { divisor?.let { decodePhoto(photo, maxOf(size.outWidth, size.outHeight) / it) }?.opaque() }.getOrNull()
        ?: throw AppError(Failure.PhotoUnreadable)
    val written = jpeg.outputStream().use { picture.compress(Bitmap.CompressFormat.JPEG, 92, it) }
    picture.recycle()
    if (!written) throw AppError(Failure.Storage)
    // A photo without these is still a photo.
    runCatching { keepOrigin(photo, jpeg) }
}

/** The picture as a JPEG can have it: with 8 bits for a color, and on white, because what is transparent would be black there. */
private fun Bitmap.opaque(): Bitmap {
    if (!hasAlpha() && config == Bitmap.Config.ARGB_8888) return this
    val opaque = createBitmap(width, height)
    Canvas(opaque).apply { drawColor(Color.WHITE); drawBitmap(this@opaque, 0f, 0f, null) }
    recycle()
    return opaque
}

private val originTags = listOf(ExifInterface.TAG_DATETIME_ORIGINAL, ExifInterface.TAG_OFFSET_TIME_ORIGINAL, ExifInterface.TAG_DATETIME,
    ExifInterface.TAG_OFFSET_TIME, ExifInterface.TAG_MAKE, ExifInterface.TAG_MODEL)

/** Copies when, where, and with which camera a photo was taken. The place is there only when the other app has handed it over. */
private fun keepOrigin(photo: File, jpeg: File) {
    val from = ExifInterface(photo)
    val to = ExifInterface(jpeg)
    originTags.forEach { tag -> from.getAttribute(tag)?.let { to.setAttribute(tag, it) } }
    to.setAttribute(ExifInterface.TAG_ORIENTATION, ExifInterface.ORIENTATION_NORMAL.toString())
    from.latLong?.takeIf { place -> place.none(Double::isNaN) }?.let { (latitude, longitude) -> to.setLatLong(latitude, longitude) }
    to.saveAttributes()
}
