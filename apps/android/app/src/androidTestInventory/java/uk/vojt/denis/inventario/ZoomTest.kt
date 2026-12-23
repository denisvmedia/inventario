package uk.vojt.denis.inventario

import android.graphics.Bitmap
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.LinearGradient
import android.graphics.Paint
import android.graphics.PorterDuff
import android.graphics.PorterDuffXfermode
import android.graphics.Shader
import android.graphics.pdf.PdfDocument
import androidx.activity.compose.setContent
import androidx.compose.runtime.Composable
import androidx.compose.ui.Modifier
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.asAndroidBitmap
import androidx.compose.ui.test.*
import androidx.compose.ui.test.junit4.createAndroidComposeRule
import androidx.compose.ui.unit.dp
import androidx.test.ext.junit.runners.AndroidJUnit4
import androidx.test.platform.app.InstrumentationRegistry
import androidx.test.uiautomator.UiDevice
import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Before
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith
import java.io.File
import kotlin.math.abs

/** Pinches with two fingers. The color of a point says where in the picture it is: red from left to right, green from top to bottom. */
@RunWith(AndroidJUnit4::class)
class ZoomTest {
    @get:Rule val ui = createAndroidComposeRule<MainActivity>()
    private val device get() = UiDevice.getInstance(InstrumentationRegistry.getInstrumentation())
    private var covered = true
    private var closing = 0f

    /** The points below are on a photo that is as wide as the screen. */
    @Before fun holdUpright() { device.setOrientationPortrait(); ui.waitForIdle() }
    @After fun letGo() = device.unfreezeRotation()

    @Test fun aWidePhotoGrowsAroundTheFingersAndMovesUpAndDown() {
        showPhoto(3200, 2400)
        val (width, height) = size("zoomable-photo")
        val top = (height - width * 0.75f) / 2
        val fingers = Offset(width * 0.3f, top + width * 0.75f * 0.2f)
        val before = place("zoomable-photo", fingers)
        assertEquals(0.3f, before.x, 0.02f)
        assertEquals(0.2f, before.y, 0.02f)
        pinch("zoomable-photo", fingers, 4f)
        assertPlace(before, place("zoomable-photo", fingers))
        assertTrue("the bars leave an enlarged photo", !covered)
        val scale = scale("zoomable-photo", fingers, width.toFloat())
        assertTrue("a large file can be enlarged 4 times, not $scale", scale > 3.5f)

        // The top edge of the photo comes down to where it is at rest, away from the bars.
        repeat(3) { drag("zoomable-photo", Offset(0f, height * 0.5f)) }
        assertEquals(0f, place("zoomable-photo", Offset(width / 2f, top + 6)).y, 0.02f)
        repeat(6) { drag("zoomable-photo", Offset(0f, -height * 0.6f)) }
        assertEquals(1f, place("zoomable-photo", Offset(width / 2f, height - top - 6)).y, 0.02f)
        assertEquals("moving an enlarged photo does not close it", 0f, closing, 0f)

        pinch("zoomable-photo", Offset(width / 2f, height / 2f), 0.1f)
        ui.waitForIdle()
        assertPlace(before, place("zoomable-photo", fingers))
        assertTrue("the bars are back", covered)
    }

    @Test fun aTallPhotoGrowsAroundTheFingers() {
        showPhoto(600, 1200)
        val (width, height) = size("zoomable-photo")
        val fingers = Offset(width * 0.6f, height * 0.7f)
        val before = place("zoomable-photo", fingers)
        pinch("zoomable-photo", fingers, 3f)
        assertPlace(before, place("zoomable-photo", fingers))
    }

    @Test fun aPageGrowsAroundTheFingers() {
        val file = File(InstrumentationRegistry.getInstrumentation().targetContext.cacheDir, "zoom-test.pdf")
        try {
            val document = PdfDocument()
            repeat(2) {
                val page = document.startPage(PdfDocument.PageInfo.Builder(600, 800, it + 1).create())
                page.canvas.drawBitmap(picture(600, 800), 0f, 0f, null)
                document.finishPage(page)
            }
            file.outputStream().use(document::writeTo)
            document.close()
            show { PdfPreview(file, 72.dp) }
            ui.waitUntil(20_000) { ui.onAllNodesWithContentDescription("1", substring = true).fetchSemanticsNodes().isNotEmpty() }
            val (width, height) = size("pdf-pages")
            drag("pdf-pages", Offset(0f, -height * 0.15f))
            for (fingers in listOf(Offset(width * 0.75f, height * 0.3f), Offset(width * 0.3f, height * 0.2f))) {
                val before = place("pdf-pages", fingers)
                pinch("pdf-pages", fingers, 1.7f)
                assertPlace(before, place("pdf-pages", fingers))
            }

            // The right edge of an enlarged page stays in view when the phone is turned.
            device.setOrientationLandscape()
            ui.waitUntil(20_000) { size("pdf-pages").let { it.width > it.height } }
            val wide = size("pdf-pages")
            pinch("pdf-pages", Offset(wide.width / 2f, wide.height / 2f), 1.7f)
            repeat(4) { drag("pdf-pages", Offset(-wide.width * 0.6f, 0f)) }
            assertTrue("the right edge is reached", place("pdf-pages", Offset(wide.width - 60f, wide.height / 2f)).x > 0.9f)
            device.setOrientationPortrait()
            ui.waitUntil(20_000) { size("pdf-pages").let { it.width < it.height } }
            assertTrue("the same side of the page is shown", place("pdf-pages", Offset(width / 2f, height / 2f)).x > 0.6f)
        } finally {
            file.delete()
        }
    }

    private fun showPhoto(width: Int, height: Int) {
        val bitmap = picture(width, height)
        show {
            ZoomablePhoto(bitmap, "photo", settled = true, tap = {}, zoomed = { covered = !it }, Modifier, Modifier,
                drag = { closing += it }, dropped = {})
        }
    }

    private fun show(content: @Composable () -> Unit) {
        ui.activityRule.scenario.onActivity { it.setContent(content = content) }
        ui.waitForIdle()
    }

    private fun size(tag: String) = ui.onNodeWithTag(tag).fetchSemanticsNode().size

    private fun picture(width: Int, height: Int) = Bitmap.createBitmap(width, height, Bitmap.Config.ARGB_8888).also {
        val canvas = Canvas(it)
        val paint = Paint()
        paint.shader = LinearGradient(0f, 0f, width.toFloat(), 0f, Color.rgb(0, 0, 128), Color.rgb(255, 0, 128), Shader.TileMode.CLAMP)
        canvas.drawPaint(paint)
        paint.shader = LinearGradient(0f, 0f, 0f, height.toFloat(), Color.BLACK, Color.GREEN, Shader.TileMode.CLAMP)
        paint.xfermode = PorterDuffXfermode(PorterDuff.Mode.ADD)
        canvas.drawPaint(paint)
    }

    /** The place in the picture, from 0 to 1, that is at a point of the screen. */
    private fun place(tag: String, point: Offset): Offset {
        val color = ui.onNodeWithTag(tag).captureToImage().asAndroidBitmap().copy(Bitmap.Config.ARGB_8888, false).getPixel(point.x.toInt(), point.y.toInt())
        assertTrue("there is no picture at $point but ${Integer.toHexString(color)}", abs(Color.blue(color) - 128) < 12)
        return Offset(Color.red(color) / 255f, Color.green(color) / 255f)
    }

    private fun scale(tag: String, point: Offset, width: Float) = 200 / width / (place(tag, point + Offset(200f, 0f)).x - place(tag, point).x)

    private fun assertPlace(expected: Offset, actual: Offset) {
        assertEquals("from left to right", expected.x, actual.x, 0.02f)
        assertEquals("from top to bottom", expected.y, actual.y, 0.02f)
    }

    private fun pinch(tag: String, center: Offset, factor: Float) {
        val from = if (factor > 1f) 60f else 60f / factor * 0.6f
        ui.onNodeWithTag(tag).performTouchInput {
            down(0, center - Offset(from, 0f))
            down(1, center + Offset(from, 0f))
            for (step in 1..20) {
                val reach = from * (1 + (factor - 1) * step / 20)
                updatePointerTo(0, center - Offset(reach, 0f))
                updatePointerTo(1, center + Offset(reach, 0f))
                move()
            }
            up(0)
            up(1)
        }
        ui.waitForIdle()
    }

    private fun drag(tag: String, by: Offset) {
        ui.onNodeWithTag(tag).performTouchInput {
            down(center - by / 2f)
            repeat(20) { moveBy(by / 20f) }
            advanceEventTime(300)
            up()
        }
        ui.waitForIdle()
    }
}
