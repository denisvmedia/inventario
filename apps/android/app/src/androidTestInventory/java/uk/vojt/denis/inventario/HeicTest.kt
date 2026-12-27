package uk.vojt.denis.inventario

import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.Color
import android.util.Base64
import androidx.exifinterface.media.ExifInterface
import androidx.test.ext.junit.runners.AndroidJUnit4
import androidx.test.filters.SdkSuppress
import androidx.test.platform.app.InstrumentationRegistry
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.delay
import kotlinx.coroutines.runBlocking
import kotlinx.coroutines.withContext
import kotlinx.coroutines.withTimeout
import okhttp3.mockwebserver.MockResponse
import okhttp3.mockwebserver.MockWebServer
import org.junit.After
import org.junit.Assert.*
import org.junit.Test
import org.junit.runner.RunWith
import java.io.File
import java.nio.ByteBuffer
import java.nio.ByteOrder

/** The server refuses photos in the HEIC format, in which many phones store them. Android reads them since version 9. */
@RunWith(AndroidJUnit4::class)
@SdkSuppress(minSdkVersion = 28)
class HeicTest {
    private val context = InstrumentationRegistry.getInstrumentation().targetContext
    private val scope = "heic-test"
    private val folder = captureDirectory(context, scope)
    private val offered = captureDirectory(context, "heic-test-gallery")

    /**
     * 48 x 32 pixels that are turned by 90 degrees to the right. Upright, the quarters are blue and red above yellow and green. From
     * 2026-05-01, taken at 50.5 N, 14.25 E.
     */
    private val heic = Base64.decode("""
        AAAAJGZ0eXBoZWljAAAAAG1pZjFNaVBybWlhZk1pSEJoZWljAAACCG1ldGEAAAAAAAAAIWhkbHIAAAAAAAAAAHBpY3QAAAAAAAAAAAAAAAAAAAAAJGRp
        bmYAAAAcZHJlZgAAAAAAAAABAAAADHVybCAAAAABAAAADnBpdG0AAAAAAAEAAABhaWluZgAAAAAAAwAAABVpbmZlAgAAAAABAABodmMxAAAAABVpbmZl
        AgAAAQACAABFeGlmAAAAAClpbmZlAgAAAQADAABtaW1lAGFwcGxpY2F0aW9uL3JkZit4bWwAAAAAKGlyZWYAAAAAAAAADmNkc2MAAgABAAEAAAAOY2Rz
        YwADAAEAAQAAAOZpcHJwAAAAxWlwY28AAAATY29scm5jbHgAAgACAAaAAAAADGNsbGkAywBAAAAAFGlzcGUAAAAAAAAAMAAAACAAAAAJaXJvdAMAAAAQ
        cGl4aQAAAAADCAgIAAAAcWh2Y0MBA3AAAACwAAAAAAAe8AD8/fj4AAALA6AAAQAXQAEMAf//A3AAAAMAsAAAAwAAAwAecCShAAEAI0IBAQNwAAADALAA
        AAMAAAMAHqAUIEHBzCOIe5FlU3AgIGAIogABAAlEAcBhcshEU2QAAAAZaXBtYQAAAAAAAAABAAEGgQIDBYaEAAAAOmlsb2MAAAAARAAAAwABAAAAAQAA
        BYQAAABfAAIAAAABAAACPAAAAS4AAwAAAAEAAANqAAACGgAAAAFtZGF0AAAAAAAAA7cAAAAGRXhpZgAATU0AKgAAAAgABgEPAAIAAAAIAAAAVgEQAAIA
        AAAGAAAAXgESAAMAAAABAAYAAAEyAAIAAAAUAAAAZIdpAAQAAAABAAAAeIglAAQAAAABAAAAvgAAAABFeGFtcGxlAFBob25lADIwMjY6MDU6MDEgMTA6
        MjA6MzAAAAKQAwACAAAAFAAAAJaQBAACAAAAFAAAAKoAAAAAMjAyNjowNTowMSAxMDoyMDozMAAyMDI2OjA1OjAxIDEwOjIwOjMwAAAEAAEAAgAAAAJO
        AAAAAAIABQAAAAMAAAD0AAMAAgAAAAJFAAAAAAQABQAAAAMAAAEMAAAAAAAAADIAAAABAAAAHgAAAAEAAAAAAAAAZAAAAA4AAAABAAAADwAAAAEAAAAA
        AAAAZDx4OnhtcG1ldGEgeG1sbnM6eD0iYWRvYmU6bnM6bWV0YS8iIHg6eG1wdGs9IlhNUCBDb3JlIDYuMC4wIj4KICAgPHJkZjpSREYgeG1sbnM6cmRm
        PSJodHRwOi8vd3d3LnczLm9yZy8xOTk5LzAyLzIyLXJkZi1zeW50YXgtbnMjIj4KICAgICAgPHJkZjpEZXNjcmlwdGlvbiByZGY6YWJvdXQ9IiIKICAg
        ICAgICAgICAgeG1sbnM6eG1wPSJodHRwOi8vbnMuYWRvYmUuY29tL3hhcC8xLjAvIgogICAgICAgICAgICB4bWxuczpwaG90b3Nob3A9Imh0dHA6Ly9u
        cy5hZG9iZS5jb20vcGhvdG9zaG9wLzEuMC8iPgogICAgICAgICA8eG1wOkNyZWF0ZURhdGU+MjAyNi0wNS0wMVQxMDoyMDozMDwveG1wOkNyZWF0ZURh
        dGU+CiAgICAgICAgIDx4bXA6TW9kaWZ5RGF0ZT4yMDI2LTA1LTAxVDEwOjIwOjMwPC94bXA6TW9kaWZ5RGF0ZT4KICAgICAgICAgPHBob3Rvc2hvcDpE
        YXRlQ3JlYXRlZD4yMDI2LTA1LTAxVDEwOjIwOjMwPC9waG90b3Nob3A6RGF0ZUNyZWF0ZWQ+CiAgICAgIDwvcmRmOkRlc2NyaXB0aW9uPgogICA8L3Jk
        ZjpSREY+CjwveDp4bXBtZXRhPgoAAABbKAGvo8KAKrT//B3//u7bLvC9fm3vhoH/uxH7Qtj/4Qr/5cLQ7WPv6YdhMxXX/TqPrFBM4HnJktJu6oQlNuSf
        dAb+QZh+DJiW3TsApP3/oXiD+bE4eASWncUNJQ==
        """, Base64.DEFAULT)

    @After fun clean() { folder.deleteRecursively(); offered.deleteRecursively() }

    private fun offer(name: String, content: ByteArray) = localUri(context, File(offered, name).apply { writeBytes(content) })

    private fun assertUpright(photo: File) {
        val picture = BitmapFactory.decodeFile(photo.path)
        assertEquals(32 to 48, picture.width to picture.height)
        val corners = listOf(4 to 4, 27 to 4, 4 to 43, 27 to 43).map { (x, y) -> picture.main(x, y) }
        assertEquals(listOf("blue", "red", "yellow", "green"), corners)
        assertEquals("a viewer turns it no further", 0, ExifInterface(photo).rotationDegrees)
    }

    private fun Bitmap.main(x: Int, y: Int): String {
        val color = getPixel(x, y)
        val (red, green, blue) = listOf(Color.red(color), Color.green(color), Color.blue(color)).map { it > 128 }
        return when {
            red && green -> "yellow"
            red -> "red"
            green -> "green"
            blue -> "blue"
            else -> "none"
        }
    }

    @Test fun aHeicPhotoBecomesAnUprightJpeg() = runBlocking {
        val staged = stageFiles(context, scope, listOf(offer("IMG_1.HEIC", heic), offer("1000012345.heic", heic), offer("photo", heic)), true) {
            throw AssertionError("refused: $it")
        }
        assertEquals(listOf("IMG_1.jpg", "${context.getString(R.string.photo_file_name)}.jpg", "photo.jpg"), staged.map { it.title })
        assertEquals("nothing else stays on the device", staged.map { it.file.name }.toSet(), folder.list()!!.toSet())
        staged.forEach { photo ->
            assertEquals("image/jpeg", photo.mime)
            assertUpright(photo.file)
            val exif = ExifInterface(photo.file)
            assertEquals(ExifInterface.ORIENTATION_NORMAL, exif.getAttributeInt(ExifInterface.TAG_ORIENTATION, 0))
            assertEquals("2026:05:01 10:20:30", exif.getAttribute(ExifInterface.TAG_DATETIME_ORIGINAL))
            assertArrayEquals(doubleArrayOf(50.5, 14.25), exif.latLong, 0.001)
            assertTrue(photo.canScan())
        }
        val scans = scanCopies(context, staged)
        scans.forEach { assertEquals("image/jpeg", it.mime); assertUpright(it.file); it.file.delete() }
    }

    @Test fun aPhotoThatTheDeviceCannotReadIsRefusedWhenItIsAdded() = runBlocking {
        val refused = mutableListOf<Failure>()
        val svg = "<svg xmlns='http://www.w3.org/2000/svg'/>".toByteArray()
        val chosen = listOf(offer("cut.heic", heic.copyOf(64)), offer("fine.heic", heic), offer("drawing.svg", svg))
        val staged = stageFiles(context, scope, chosen, true) { refused += it }
        assertEquals(listOf(Failure.PhotoUnreadable, Failure.PhotoUnreadable), refused)
        assertEquals("the others are added", listOf("fine.jpg"), staged.map { it.title })
        assertEquals(1, folder.list()!!.size)
    }

    @Test fun aTransparentPictureGetsAWhiteBackground() = runBlocking {
        // A bitmap file of 2 x 2 pixels with 4 bytes for each, the last one for the opacity. All of them are 0.
        val bmp = ByteBuffer.allocate(138).order(ByteOrder.LITTLE_ENDIAN).put("BM".toByteArray()).putInt(138).putInt(0).putInt(122)
            .putInt(108).putInt(2).putInt(2).putShort(1).putShort(32).putInt(3).putInt(16).putLong(0).putLong(0)
            .putInt(0xFF0000).putInt(0xFF00).putInt(0xFF).putInt(0xFF shl 24).putInt(0x73524742).array()
        val staged = stageFile(context, folder, offer("logo.bmp", bmp), asPhoto = false)
        assertEquals("logo.jpg", staged.title)
        assertEquals(Color.WHITE, BitmapFactory.decodeFile(staged.file.path).getPixel(0, 0))
    }

    @Test fun aJpegKeepsEveryByte() = runBlocking {
        val heicAsJpeg = stageFile(context, folder, offer("a.heic", heic), asPhoto = true).file.readBytes()
        val staged = stageFile(context, folder, offer("b.jpg", heicAsJpeg), asPhoto = true)
        assertEquals("b.jpg", staged.title)
        assertArrayEquals(heicAsJpeg, staged.file.readBytes())
    }

    /** What an app without the conversion has left in the queue. */
    @Test fun aHeicThatWaitsIsConvertedAndSent() = runBlocking {
        MockWebServer().use { server ->
            val endpoint = Endpoint.parse(server.url("/").toString(), allowLocalHttp = true)
            val account = Account("a", "Member", "member@example.org")
            val active = Active(Connection(endpoint, Session(account, "access", "refresh", "csrf", System.currentTimeMillis() + 999_000)), account, "scope")
            File(folder, "old.asset").writeBytes(heic)
            File(folder, "old.json").writeText(obj("account" to active.mediaKey(), "group" to "home", "item" to "item-1", "backup" to false,
                "kind" to "commodity", "document" to false, "title" to "Bike.heic", "mime" to "image/heic", "sent" to "", "tried" to 1L).toString())
            server.enqueue(MockResponse().setHeader("Content-Type", "application/json")
                .setBody("""{"id":"file-1","type":"files","attributes":{"path":"Bike","mime_type":"image/jpeg","type":"image"}}"""))
            server.enqueue(MockResponse().setHeader("Content-Type", "application/json").setBody("{}"))
            withContext(Dispatchers.Main) {
                val queue = UploadQueue(folder, this, ready = { it.forServer(context) }) { active }
                queue.resume()
                withTimeout(30_000) { while (queue.finished == 0) delay(20) }
            }
            val body = server.takeRequest().body.readByteArray()
            val text = body.toString(Charsets.ISO_8859_1)
            assertTrue(text.take(400), text.contains("filename=\"Bike.jpg\"") && text.contains("Content-Type: image/jpeg"))
            val start = text.indexOf("\u00FF\u00D8\u00FF")
            assertTrue("the body is a JPEG", start > 0)
            assertEquals("nothing stays on the device", 0, folder.list()!!.size)
            assertUpright(File(folder, "sent.jpg").apply { writeBytes(body.copyOfRange(start, body.size)) })
            assertTrue(server.takeRequest().path!!.endsWith("/files/file-1/links"))
        }
    }
}
