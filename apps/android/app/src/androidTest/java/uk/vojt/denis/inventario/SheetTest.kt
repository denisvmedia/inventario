package uk.vojt.denis.inventario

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
import androidx.compose.ui.test.*
import androidx.compose.ui.test.junit4.createAndroidComposeRule
import androidx.test.espresso.Espresso
import androidx.test.ext.junit.runners.AndroidJUnit4
import kotlinx.coroutines.CompletableDeferred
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
    private lateinit var back: OnBackPressedDispatcher

    @Before fun show() = show("What was typed") {
        AppSheet({ open = false }, "Title", busy) {
            back = LocalOnBackPressedDispatcherOwner.current!!.onBackPressedDispatcher
            Text("What was typed")
        }
    }

    private fun show(text: String, sheet: @Composable () -> Unit) {
        ui.runOnUiThread { ui.activity.setContent { if (open) sheet() } }
        ui.waitUntil(conditionDescription = "the sheet is on the screen", timeoutMillis = 30_000) { ui.onNodeWithText(text).isDisplayed() }
        ui.waitForIdle()
    }

    @Test fun backWaitsForTheAnswer() = waits(Espresso::pressBackUnconditionally)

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
        ui.mainClock.autoAdvance = false
        tapBeside()
        ui.mainClock.advanceTimeBy(48)
        assertTrue(ui.onNodeWithText("What was typed").fetchSemanticsNode().positionInWindow.y > place.top)
        busy = true
        ui.mainClock.autoAdvance = true
        assertEquals(place, place())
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

    private fun tapBeside() { ui.onNode(isDialog()).performTouchInput { click(Offset(centerX, height * 0.2f)) } }
    private fun swipe() { ui.onNodeWithText("Title").performTouchInput { swipe(center, center + Offset(0f, 900f), 100) } }
    private fun place() = ui.onNodeWithText("What was typed").assertIsDisplayed().fetchSemanticsNode().boundsInWindow
}
