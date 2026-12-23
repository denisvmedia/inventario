package uk.vojt.denis.inventario

import androidx.compose.ui.semantics.SemanticsActions
import androidx.compose.ui.test.*
import androidx.compose.ui.test.junit4.createAndroidComposeRule
import androidx.compose.ui.text.AnnotatedString
import androidx.test.platform.app.InstrumentationRegistry
import kotlinx.coroutines.test.StandardTestDispatcher
import org.junit.Assume.assumeTrue
import org.junit.Rule

/** What the smoke tests of both apps do with the screen. */
abstract class SmokeTest {
    // Queue recompositions so test frames cannot re-enter a dialog's active measure pass.
    @OptIn(ExperimentalTestApi::class)
    @get:Rule val ui = createAndroidComposeRule<MainActivity>(effectContext = StandardTestDispatcher())

    protected val password = "TestPassword123"

    protected fun waitForTag(tag: String) = ui.waitUntil(conditionDescription = "the $tag is on the screen", timeoutMillis = 30_000) {
        ui.onAllNodesWithTag(tag, useUnmergedTree = true).fetchSemanticsNodes().isNotEmpty()
    }

    protected fun search(value: String) {
        waitForTag("search")
        ui.onNodeWithTag("search").performSemanticsAction(SemanticsActions.SetText) { it(AnnotatedString(value)) }
        waitFor(value)
    }

    protected fun hasLabel(label: String) = hasText(label) or hasContentDescription(label)

    protected fun field(label: String): SemanticsNodeInteraction {
        val matcher = hasSetTextAction() and hasText(label, substring = true) and isEnabled()
        val fields = ui.onAllNodes(matcher)
        ui.waitUntil(conditionDescription = "editable field $label", timeoutMillis = 20_000) {
            fields.fetchSemanticsNodes().isNotEmpty()
        }
        return ui.onNode(matcher)
    }

    protected fun fill(label: String, value: String) {
        field(label).performSemanticsAction(SemanticsActions.SetText) { it(AnnotatedString(value)) }
    }

    protected fun waitFor(label: String) {
        try {
            ui.waitUntil(conditionDescription = "text $label", timeoutMillis = 30_000) {
                ui.onAllNodes(hasLabel(label)).fetchSemanticsNodes().isNotEmpty()
            }
        } catch (error: ComposeTimeoutException) {
            val screen = ui.onRoot().printToString(maxDepth = 5)
            throw AssertionError("Expected '$label' on the current screen:\n$screen", error)
        }
    }
    protected fun waitForTextPart(label: String) = ui.waitUntil(20_000) {
        ui.onAllNodesWithText(label, substring = true).fetchSemanticsNodes().isNotEmpty()
    }
    protected fun click(label: String, last: Boolean = false) {
        val button = hasLabel(label) and hasClickAction() and
            !hasSetTextAction() and isEnabled()
        val buttons = ui.onAllNodes(button)
        ui.waitUntil(conditionDescription = "clickable control $label", timeoutMillis = 20_000) {
            buttons.fetchSemanticsNodes().isNotEmpty()
        }
        (if (last) buttons.onLast() else buttons.onFirst()).performSemanticsAction(SemanticsActions.OnClick) { it() }
    }

    /** The address of the isolated server. Without one there is nothing to test against. */
    protected fun server(): String {
        val address = InstrumentationRegistry.getArguments().getString("server")
        assumeTrue("Set the isolated Android smoke backend with -e server", !address.isNullOrBlank())
        return address!!
    }
}
