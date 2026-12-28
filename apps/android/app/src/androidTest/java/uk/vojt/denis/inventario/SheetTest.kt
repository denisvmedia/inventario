package uk.vojt.denis.inventario

import android.view.KeyEvent
import android.view.View
import androidx.activity.BackEventCompat
import androidx.activity.OnBackPressedDispatcher
import androidx.activity.compose.LocalOnBackPressedDispatcherOwner
import androidx.activity.compose.setContent
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Rect
import androidx.compose.ui.platform.LocalView
import androidx.compose.ui.test.*
import androidx.compose.ui.test.junit4.createAndroidComposeRule
import androidx.test.ext.junit.runners.AndroidJUnit4
import androidx.test.platform.app.InstrumentationRegistry
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.delay
import kotlinx.coroutines.test.StandardTestDispatcher
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Before
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith
import java.io.IOException

/** The ways to dismiss a sheet, while the server has not answered yet and after that. */
@RunWith(AndroidJUnit4::class)
class SheetTest {
    // Queue recompositions so test frames cannot re-enter a dialog's active measure pass.
    @OptIn(ExperimentalTestApi::class)
    @get:Rule val ui = createAndroidComposeRule<MainActivity>(effectContext = StandardTestDispatcher())
    private var open by mutableStateOf(true)
    private var busy by mutableStateOf(true)
    private var error by mutableStateOf(false)
    private lateinit var back: OnBackPressedDispatcher
    private lateinit var sheetView: View

    @Before fun show() = show("What was typed") {
        AppSheet({ open = false }, "Title", busy) {
            sheetView = LocalView.current
            back = LocalOnBackPressedDispatcherOwner.current!!.onBackPressedDispatcher
            if (error) Text("An error\nin two lines")
            Text("What was typed")
        }
    }

    private fun show(text: String, sheet: @Composable () -> Unit) {
        ui.runOnUiThread { ui.activity.setContent { if (open) sheet() } }
        ui.waitUntil(conditionDescription = "the sheet is on the screen", timeoutMillis = 30_000) { ui.onNodeWithText(text).isDisplayed() }
        ui.waitForIdle()
    }

    @Test fun backWaitsForTheAnswer() = waits {
        // Espresso can wait on the activity underneath the modal window on Android 16.
        // Send the system key only once the sheet itself owns window focus.
        ui.waitUntil(conditionDescription = "the sheet has window focus", timeoutMillis = 10_000) {
            ui.runOnUiThread { sheetView.hasWindowFocus() }
        }
        InstrumentationRegistry.getInstrumentation().sendKeyDownUpSync(KeyEvent.KEYCODE_BACK)
        ui.waitForIdle()
    }

    @Test fun theBackGestureWaitsForTheAnswer() = waits {
        ui.runOnUiThread {
            back.dispatchOnBackStarted(BackEventCompat(0f, 900f, 0f, BackEventCompat.EDGE_LEFT))
            back.dispatchOnBackProgressed(BackEventCompat(500f, 900f, 0.8f, BackEventCompat.EDGE_LEFT))
        }
        ui.waitForIdle()
        ui.runOnUiThread { back.onBackPressed() }
    }

    @Test fun aTapBesideTheSheetWaitsForTheAnswer() = waits(::tapBeside)

    @Test fun aSwipeWaitsForTheAnswer() = waits(::swipe)

    @Test fun aSheetOnItsWayOutComesBackWhenTheWorkBegins() {
        busy = false
        val place = place()
        leave(place)
        busy = true
        ui.mainClock.autoAdvance = true
        assertEquals(place, place())
    }

    @Test fun aSheetOnItsWayBackMakesRoomForTheError() {
        busy = false
        val place = place()
        for (wait in listOf(16L, 48L, 160L)) {
            leave(place)
            busy = true
            ui.mainClock.advanceTimeBy(wait)
            busy = false
            error = true
            ui.mainClock.autoAdvance = true
            assertEquals("after $wait ms", place, place())
            error = false
            assertEquals("without the error", place, place())
        }
    }

    @Test fun aChoiceWaitsForTheAnswerAndShowsTheError() {
        val answer = CompletableDeferred<Unit>()
        var calls = 0
        show("Viewer") {
            val change = rememberMutation()
            ChoiceSheet("Title", listOf(Choice("viewer", "Viewer")), null, { open = false }, change) {
                change.run({ open = false }) { calls++; answer.await() }
            }
        }
        repeat(2) { ui.onNodeWithText("Viewer").performClick() }
        swipe()
        ui.onNodeWithText("Viewer").assertIsDisplayed()
        answer.completeExceptionally(IOException())
        val error = ui.activity.getString(R.string.error_network)
        ui.waitUntil(conditionDescription = "the error is on the screen", timeoutMillis = 30_000) { ui.onNodeWithText(error).isDisplayed() }
        assertEquals(1, calls)
        swipe()
        ui.waitUntil(conditionDescription = "the sheet is closed", timeoutMillis = 30_000) { !open }
    }

    @Test fun theLastRowStaysAboveTheNavigationBarWhenTheErrorComes() {
        busy = false
        val place = place()
        // The answer can come before, during and after an animation of the sheet.
        for (wait in listOf(0L, 16L, 48L, 160L, 320L, 1000L)) {
            for (failed in listOf(true, false)) {
                ui.mainClock.autoAdvance = false
                busy = true
                ui.mainClock.advanceTimeBy(wait)
                busy = false
                error = failed
                ui.mainClock.autoAdvance = true
                assertEquals("after $wait ms, error $failed", place, place())
            }
        }
    }

    @Test fun theLastChoiceStaysAboveTheNavigationBarWhenTheErrorComes() {
        var wait = 0L
        show("Owner") {
            val change = rememberMutation()
            ChoiceSheet("Title", listOf(Choice("viewer", "Viewer"), Choice("owner", "Owner")), null, { open = false }, change) {
                change.run({ open = false }) { delay(wait); throw IOException() }
            }
        }
        val bottom = bottom("Owner")
        for (time in listOf(1L, 16L, 24L, 32L, 48L, 160L, 1000L)) {
            wait = time
            ui.onNodeWithText("Viewer").performClick()
            ui.waitUntil(conditionDescription = "the error is on the screen", timeoutMillis = 30_000) {
                ui.onNodeWithText(ui.activity.getString(R.string.error_network)).isDisplayed()
            }
            assertEquals("after $wait ms", bottom, bottom("Owner"), 1f)
        }
    }

    private fun waits(dismiss: () -> Unit) {
        val place = place()
        dismiss()
        assertEquals(place, place())
        busy = false
        ui.waitForIdle()
        assertEquals(place, place())
        dismiss()
        ui.waitUntil(conditionDescription = "the sheet is closed", timeoutMillis = 30_000) { !open }
    }

    /** Stops the clock while the sheet slides away. */
    private fun leave(place: Rect) {
        ui.mainClock.autoAdvance = false
        tapBeside()
        ui.mainClock.advanceTimeBy(48)
        assertTrue(ui.onNodeWithText("What was typed").fetchSemanticsNode().positionInWindow.y > place.top)
    }

    private fun tapBeside() { ui.onNode(isDialog()).performTouchInput { click(Offset(centerX, height * 0.2f)) } }
    private fun swipe() { ui.onNodeWithText("Title").performTouchInput { swipe(center, center + Offset(0f, 900f), 100) } }
    private fun bottom(text: String): Float {
        ui.waitForIdle()
        return ui.onNodeWithText(text).fetchSemanticsNode().let { it.positionInWindow.y + it.size.height }
    }
    private fun place() = ui.onNodeWithText("What was typed").assertIsDisplayed().fetchSemanticsNode().boundsInWindow
}
