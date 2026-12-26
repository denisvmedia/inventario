package uk.vojt.denis.inventario

import androidx.activity.compose.setContent
import androidx.compose.material3.SnackbarHostState
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.saveable.LocalSaveableStateRegistry
import androidx.compose.runtime.saveable.SaveableStateRegistry
import androidx.compose.runtime.setValue
import androidx.compose.ui.semantics.ProgressBarRangeInfo
import androidx.compose.ui.semantics.SemanticsProperties
import androidx.compose.ui.test.*
import androidx.compose.ui.unit.DpSize
import androidx.compose.ui.unit.dp
import androidx.lifecycle.ViewModelStore
import androidx.lifecycle.ViewModelStoreOwner
import androidx.lifecycle.viewmodel.compose.LocalViewModelStoreOwner
import androidx.test.espresso.Espresso
import androidx.test.ext.junit.runners.AndroidJUnit4
import androidx.test.platform.app.InstrumentationRegistry
import java.util.concurrent.ConcurrentLinkedQueue
import java.util.concurrent.CountDownLatch
import java.util.concurrent.TimeUnit
import kotlinx.coroutines.runBlocking
import okhttp3.mockwebserver.Dispatcher
import okhttp3.mockwebserver.MockResponse
import okhttp3.mockwebserver.MockWebServer
import okhttp3.mockwebserver.RecordedRequest
import org.json.JSONObject
import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Before
import org.junit.Test
import org.junit.runner.RunWith

/** The pages of the account against a server that refuses what the test wants it to refuse. */
@RunWith(AndroidJUnit4::class)
class AccountPagesTest : SmokeTest() {
    private val server = MockWebServer()
    private lateinit var connection: Connection
    private val api get() = InventoryApi(connection)

    /** The answers that differ from the usual ones, by the end of the path. */
    private val answers = mutableMapOf<String, () -> MockResponse>()
    private val asked = ConcurrentLinkedQueue<Pair<String, String>>()

    @Before fun start() {
        server.dispatcher = object : Dispatcher() {
            override fun dispatch(request: RecordedRequest): MockResponse {
                val path = request.requestUrl!!.encodedPath.removePrefix("/api/v1")
                if (request.method != "GET") asked += "${request.method} $path" to request.body.readUtf8()
                return answers["${request.method} $path"]?.invoke() ?: when (path) {
                    "/groups" -> json("""{"data":[{"id":"g1","type":"groups","attributes":
                        {"slug":"home","name":"Home","group_currency":"EUR","current_user_role":"owner"}}],"meta":{"total_pages":1}}""")
                    "/auth/me" -> json("""{"id":"u1","name":"Member","email":"$EMAIL","has_password":true}""")
                    "/auth/mfa/status" -> json("""{"state":"none","backup_codes_remaining":0}""")
                    "/auth/mfa/setup" -> json("""{"secret":"KEY","qr_code_url":"otpauth://totp/Inventario:member?secret=KEY"}""")
                    "/auth/mfa/verify" -> json("""{"backup_codes":["ABCDE-FGHIJ","KLMNO-PQRST"]}""")
                    else -> json("""{"data":[],"meta":{}}""")
                }
            }
        }
        server.start()
        connection = Connection(Endpoint.parse(server.url("/").toString(), allowLocalHttp = true),
            Session(Account("u1", "Member", EMAIL), "access", "refresh", "csrf", System.currentTimeMillis() + 999_000L))
    }

    @After fun stop() = server.close()

    private fun json(text: String, status: Int = 200) =
        MockResponse().setResponseCode(status).setHeader("Content-Type", "application/json").setBody(text)
    private fun refused(code: String) = json("""{"errors":[{"code":"$code"}]}""", 422)
    private fun text(id: Int) = ui.activity.getString(id)
    private fun show(content: @Composable () -> Unit) = ui.activityRule.scenario.onActivity { it.setContent { InventarioTheme(content) } }
    private fun gone(label: String) = ui.waitUntil(conditionDescription = "$label is gone", timeoutMillis = 20_000) {
        ui.onAllNodes(hasLabel(label) and hasClickAction()).fetchSemanticsNodes().isEmpty()
    }

    private fun typed(label: String) = field(label).fetchSemanticsNode().config[SemanticsProperties.EditableText].text

    /** Shows [content]. The result ends the app and brings it back as the system does: with nothing but the saved state. */
    private fun showForRestart(content: @Composable () -> Unit): () -> Unit {
        class Process(val state: SaveableStateRegistry) : ViewModelStoreOwner { override val viewModelStore = ViewModelStore() }
        var process by mutableStateOf<Process?>(Process(SaveableStateRegistry(null) { true }))
        show {
            process?.let {
                CompositionLocalProvider(LocalSaveableStateRegistry provides it.state, LocalViewModelStoreOwner provides it, content = content)
            }
        }
        return {
            val saved = ui.runOnIdle { process!!.state.performSave().also { process = null } }
            ui.runOnIdle { process = Process(SaveableStateRegistry(saved) { true }) }
        }
    }

    private fun turnOn() {
        click("Set up")
        fill("Verification code", "123456")
        click("Turn on")
    }

    @OptIn(ExperimentalTestApi::class)
    @Test fun aWideScreenOffersNoWayPastTheBackupCodes() {
        show {
            DeviceConfigurationOverride(DeviceConfigurationOverride.ForcedSize(DpSize(1000.dp, 700.dp))) {
                SignedIn(Active(connection, Account("u1", "Member", EMAIL), "scope"), {}, {})
            }
        }
        click("Settings")
        click(text(R.string.account_hint))
        click("Two-step sign-in")
        waitFor("Places")
        turnOn()
        waitForTextPart("ABCDE-FGHIJ")
        gone("Places")

        click("Back")
        waitFor(text(R.string.leave_codes))
        click("Cancel")
        ui.waitForIdle()
        Espresso.pressBack()
        waitFor(text(R.string.leave_codes))
        waitForTextPart("ABCDE-FGHIJ")
        click("I saved them", last = true)
        waitFor("Change password")
        waitFor("Places")
    }

    @Test fun theBackupCodesOutliveTheScreenThatAskedForThem() {
        val release = CountDownLatch(1)
        answers["POST /auth/mfa/verify"] = {
            release.await(30, TimeUnit.SECONDS)
            json("""{"backup_codes":["ABCDE-FGHIJ"]}""")
        }
        var left = false
        val page = @Composable { TwoStepScreen(api, EMAIL, SnackbarHostState(), {}) { left = true } }
        show(page)
        turnOn()
        ui.waitUntil(20_000) { asked.any { it.first == "POST /auth/mfa/verify" } }
        ui.onNode(hasProgressBarRangeInfo(ProgressBarRangeInfo.Indeterminate)).assertExists()
        Espresso.pressBackUnconditionally()
        ui.waitForIdle()
        assertFalse("the page waits for the codes", left)

        ui.activityRule.scenario.recreate()
        show(page)
        release.countDown()
        waitForTextPart("ABCDE-FGHIJ")
        ui.activityRule.scenario.recreate()
        show(page)
        waitForTextPart("ABCDE-FGHIJ")
        click("I saved them")
        waitFor("Set up")
    }

    @Test fun theQuestionAboutTheBackupCodesGoesWithTheCodes() {
        val restart = showForRestart { TwoStepScreen(api, EMAIL, SnackbarHostState(), {}) {} }
        turnOn()
        waitForTextPart("ABCDE-FGHIJ")
        click("Back")
        waitFor(text(R.string.leave_codes))
        restart()
        waitFor("Set up")
        ui.onNodeWithText(text(R.string.leave_codes)).assertDoesNotExist()
    }

    @Test fun turningTwoStepOffNeedsAPasswordFirst() {
        var password = false
        answers["GET /auth/me"] = { json("""{"id":"u1","name":"Member","email":"$EMAIL","has_password":$password}""") }
        answers["GET /auth/mfa/status"] = { json("""{"state":"active","backup_codes_remaining":8}""") }
        answers["POST /auth/change-password"] = { password = true; json("{}") }
        show { TwoStepScreen(api, EMAIL, SnackbarHostState(), {}) {} }
        waitFor(text(R.string.turn_off_needs_password))
        ui.onNodeWithText("Turn off").assertDoesNotExist()
        click("Change password")
        fill("New password", "Correct-Horse-7")
        ui.onNode(hasSetTextAction() and hasText("Current password", substring = true)).assertDoesNotExist()
        click("Change password", last = true)
        waitFor("Turn off")
        ui.onNodeWithText(text(R.string.turn_off_needs_password)).assertDoesNotExist()
    }

    @Test fun aWrongCodeStandsUnderItsField() {
        answers["POST /auth/mfa/verify"] = { MockResponse().setResponseCode(422).setBody("Invalid code\n") }
        show { TwoStepScreen(api, EMAIL, SnackbarHostState(), {}) {} }
        turnOn()
        waitForTextPart(text(R.string.error_code_refused))
        field("Verification code").assertTextContains(text(R.string.error_code_refused))
    }

    @Test fun turningTwoStepOffSaysWhatHappensAndWhatIsWrong() {
        answers["GET /auth/mfa/status"] = { json("""{"state":"active","backup_codes_remaining":8}""") }
        answers["POST /auth/mfa/disable"] = { MockResponse().setResponseCode(422).setBody("Invalid credentials\n") }
        show { TwoStepScreen(api, EMAIL, SnackbarHostState(), {}) {} }
        click("Turn off")
        waitFor(text(R.string.turn_off_hint))
        fill("Password", "wrong")
        fill("Verification code", "ABCDE-FGHIJ")
        click("Turn off", last = true)
        waitForTextPart(text(R.string.error_wrong_password))
        field("Password").assertTextContains(text(R.string.error_wrong_password))
        assertEquals("ABCDE-FGHIJ", JSONObject(asked.last().second).getString("backup_code"))

        answers["POST /auth/mfa/disable"] = { MockResponse().setResponseCode(422).setBody("Invalid code\n") }
        click("Turn off", last = true)
        waitForTextPart(text(R.string.error_code_refused))
        field("Verification code").assertTextContains(text(R.string.error_code_refused))
    }

    @Test fun aRefusedDeletionSaysWhy() {
        var copies = 0
        var signedOut = false
        show { DeleteAccountSheet(api, {}, { copies++ }) { signedOut = true } }
        waitFor(text(R.string.delete_intro))
        click("Copy of my data")
        assertEquals(1, copies)
        fill("Password", "secret")
        for ((code, message) in listOf("auth.delete.last_owner" to R.string.error_sole_owner, "auth.delete.owns_content" to R.string.error_owns_content)) {
            answers["DELETE /auth/me"] = { refused(code) }
            click("Delete my account")
            waitFor(text(message))
        }
        answers["DELETE /auth/me"] = { json("{}", 503) }
        click("Delete my account")
        waitFor(text(R.string.error_server))
        answers["DELETE /auth/me"] = { refused("auth.delete.invalid_password") }
        click("Delete my account")
        waitForTextPart(text(R.string.error_wrong_password))
        field("Password").assertTextContains(text(R.string.error_wrong_password))
        assertFalse(signedOut)
    }

    @Test fun anAccountWithoutAPasswordIsNotAskedForOne() {
        answers["GET /auth/me"] = { json("{}", 503) }
        var signedOut = false
        show { DeleteAccountSheet(api, {}, {}) { signedOut = true } }
        waitFor("Try again")
        ui.onNode(hasSetTextAction()).assertDoesNotExist()
        ui.onNode(hasText("Delete my account") and hasClickAction()).assertIsNotEnabled()

        answers["GET /auth/me"] = { json("""{"id":"u1","email":"$EMAIL","has_password":false}""") }
        answers["DELETE /auth/me"] = { MockResponse().setResponseCode(204) }
        click("Try again")
        waitFor(text(R.string.delete_no_password))
        ui.onNode(hasSetTextAction()).assertDoesNotExist()
        click("Delete my account")
        ui.waitUntil(20_000) { signedOut }
        assertEquals("DELETE /auth/me" to "{}", asked.last())
    }

    @Test fun anAccountThatHasGotAPasswordIsAskedForIt() {
        var password = false
        answers["GET /auth/me"] = { json("""{"id":"u1","email":"$EMAIL","has_password":$password}""") }
        answers["DELETE /auth/me"] = { password = true; MockResponse().setResponseCode(400).setBody("Password is required\n") }
        var signedOut = false
        show { DeleteAccountSheet(api, {}, {}) { signedOut = true } }
        waitFor(text(R.string.delete_no_password))
        click("Delete my account")
        fill("Password", "secret")
        assertFalse(signedOut)
        answers["DELETE /auth/me"] = { MockResponse().setResponseCode(204) }
        click("Delete my account")
        ui.waitUntil(20_000) { signedOut }
        assertEquals("secret", JSONObject(asked.last().second).getString("password"))
    }

    private val home = Group("g1", "home", "Home", "EUR", "owner")

    private fun newToken() = json("""{"token":{"id":"t1","name":"Script","scope":"read_only"},"secret":"inv_pat_NEW"}""")

    private fun createToken(delivery: Boolean = false) {
        click(text(if (delivery) R.string.delivery_token else R.string.create_token))
        if (!delivery) fill(text(R.string.token_name), "Script")
        fill("Current password", "secret")
        click("Create", last = true)
    }

    @Test fun aNewTokenOutlivesTheScreenThatAskedForIt() = newTokenOutlivesTheScreen(delivery = false) {
        ApiTokensScreen(api, listOf(home), SnackbarHostState(), {}, it)
    }

    @Test fun aNewDeliveryTokenOutlivesTheScreenThatAskedForIt() = newTokenOutlivesTheScreen(delivery = true) {
        DeliveryScreen(home, api, SnackbarHostState(), {}, it)
    }

    private fun newTokenOutlivesTheScreen(delivery: Boolean, page: @Composable (back: () -> Unit) -> Unit) {
        val release = CountDownLatch(1)
        answers["POST /users/me/api-tokens"] = {
            release.await(30, TimeUnit.SECONDS)
            newToken()
        }
        var left = false
        val shown = @Composable { page { left = true } }
        show(shown)
        createToken(delivery)
        ui.waitUntil(20_000) { asked.isNotEmpty() }

        ui.activityRule.scenario.recreate()
        show(shown)
        release.countDown()
        waitForTextPart("inv_pat_NEW")
        gone("Create")
        ui.activityRule.scenario.recreate()
        show(shown)
        waitForTextPart("inv_pat_NEW")
        assertEquals("one token", 1, asked.size)

        Espresso.pressBack()
        waitFor(text(R.string.leave_token))
        click("Cancel")
        click("Back")
        waitFor(text(R.string.leave_token))
        click("Cancel")
        assertFalse("the token is not copied", left)
        val another = hasLabel(text(if (delivery) R.string.delivery_token else R.string.create_token)) and hasClickAction() and isEnabled()
        ui.onNode(another).assertDoesNotExist()
        click("Copy")
        ui.waitUntil(20_000) { ui.onAllNodes(another).fetchSemanticsNodes().isNotEmpty() }
        click("Back")
        ui.waitUntil(20_000) { left }
        ui.onNodeWithText(text(R.string.leave_token)).assertDoesNotExist()
    }

    @Test fun aNewTokenIsNotInTheSavedState() {
        answers["POST /users/me/api-tokens"] = ::newToken
        val restart = showForRestart { DeliveryScreen(home, api, SnackbarHostState(), {}) {} }
        createToken(delivery = true)
        waitForTextPart("inv_pat_NEW")
        restart()
        waitFor(text(R.string.delivery_token))
        ui.onNode(hasText("inv_pat_NEW", substring = true)).assertDoesNotExist()
        gone("Create")
    }

    @OptIn(ExperimentalTestApi::class)
    @Test fun aWideScreenOffersNoWayPastANewToken() {
        answers["POST /users/me/api-tokens"] = ::newToken
        show {
            DeviceConfigurationOverride(DeviceConfigurationOverride.ForcedSize(DpSize(1000.dp, 700.dp))) {
                SignedIn(Active(connection, Account("u1", "Member", EMAIL), "scope"), {}, {})
            }
        }
        click("Settings")
        click(text(R.string.account_hint))
        click(text(R.string.api_tokens))
        waitFor("Places")
        createToken()
        waitForTextPart("inv_pat_NEW")
        gone("Places")
        gone("Create token")
        click("Back")
        waitFor(text(R.string.leave_token))
        click("Leave")
        waitFor("Change password")
        waitFor("Places")
    }

    @Test fun aDeletedTokenIsNotAskedAbout() {
        answers["POST /users/me/api-tokens"] = ::newToken
        answers["GET /users/me/api-tokens"] = { json("""{"tokens":[{"id":"t1","name":"Script","scope":"read_only"}]}""") }
        var left = false
        show { ApiTokensScreen(api, listOf(home), SnackbarHostState(), {}) { left = true } }
        createToken()
        waitForTextPart("inv_pat_NEW")
        click(text(R.string.revoke_token))
        click(text(R.string.revoke_token), last = true)
        waitFor(text(R.string.create_token))
        ui.onNode(hasText("inv_pat_NEW", substring = true)).assertDoesNotExist()
        click("Back")
        ui.waitUntil(20_000) { left }
    }

    /** The app has the new password for the first step, so only the code is left to enter. */
    @Test fun aNewPasswordLeadsToTheCodeOfTheSecondStep() {
        answers["GET /auth/mfa/status"] = { json("""{"state":"active","backup_codes_remaining":8}""") }
        answers["POST /auth/login"] = { json("""{"mfa_required":true,"mfa_token":"challenge"}""") }
        answers["POST /auth/login/mfa"] = {
            json("""{"user":{"id":"u1","name":"Member","email":"$EMAIL"},"access_token":"next","csrf_token":"next","expires_in":900}""")
                .addHeader("Set-Cookie", "refresh_token=next; HttpOnly; Path=/api/v1")
        }
        val store = object : ConnectionStore {
            var value = SavedConnection(connection.endpoint, "scope",
                Session(Account("u1", "Member", EMAIL), "access", "refresh", "csrf", System.currentTimeMillis() + 999_000L))
            override fun read() = value
            override fun write(value: SavedConnection) { this.value = value }
        }
        val connections = Connections(store)
        val signIn = MobileSignIn(connections)
        val app = @Composable {
            ServerGate(connections, { active, change -> SignIn(active, signIn, change) }) { active, _ ->
                AccountScreen(InventoryApi(active.connection), emptyList(), SnackbarHostState(), false, {}, {})
            }
        }
        show(app)
        waitForTextPart("8")
        click("Change password")
        fill("Current password", "Old-Horse-7")
        fill("New password", "Correct-Horse-7")
        click("Change password", last = true)
        waitFor(text(R.string.mfa_title))
        waitFor(text(R.string.password_changed))
        ui.onNodeWithText(text(R.string.error_expired)).assertDoesNotExist()
        assertEquals("nothing opens the account before the code", null, store.value.session)

        ui.activityRule.scenario.recreate()
        show(app)
        fill(text(R.string.code), "123456")
        waitFor("Edit profile")
        assertEquals(listOf("POST /auth/change-password", "POST /auth/login", "POST /auth/login/mfa"), asked.map { it.first })
        assertEquals("Correct-Horse-7", JSONObject(asked.elementAt(1).second).getString("password"))
        assertEquals("challenge", JSONObject(asked.last().second).getString("mfa_token"))
        assertEquals("next", store.value.session?.refresh)
    }

    @Test fun aFormKeepsItsValuesButNotThePassword() {
        val groups = runBlocking { api.groups() }
        val token = NewToken()
        val restart = showForRestart { TokenSheet(api, groups, null, "Script", token) {} }
        fill(text(R.string.token_name), "Printer")
        fill("Current password", "secret")
        assertEquals(6, typed("Current password").length)
        restart()
        assertEquals("Printer", typed(text(R.string.token_name)))
        assertEquals("", typed("Current password"))
    }

    @Test fun aRefusedAccessTokenSaysWhyAtTheField() {
        answers["GET /auth/mfa/status"] = { json("{}", 503) }
        val groups = runBlocking { api.groups() }
        val token = NewToken()
        show { TokenSheet(api, groups, null, "Script", token) {} }
        fill("Current password", "secret")
        val path = "POST /users/me/api-tokens"
        answers[path] = { refused("api_token.invalid_password") }
        click("Create", last = true)
        waitForTextPart(text(R.string.error_wrong_password))
        field("Current password").assertTextContains(text(R.string.error_wrong_password))

        ui.onNode(hasSetTextAction() and hasText("Verification code", substring = true)).assertDoesNotExist()
        answers[path] = { refused("api_token.invalid_mfa_code") }
        click("Create", last = true)
        waitForTextPart(text(R.string.error_code_refused))
        field("Verification code").assertTextContains(text(R.string.error_code_refused))

        answers[path] = { refused("api_token.limit_reached") }
        fill("Verification code", "123456")
        click("Create", last = true)
        waitFor(text(R.string.error_token_limit))
        assertEquals("123456", JSONObject(asked.last().second).getString("totp_code"))
    }

    @Test fun theCodeThatAnAccessTokenNeedsGetsTheCursor() {
        // Without touch mode the window gives the focus to a field by itself.
        InstrumentationRegistry.getInstrumentation().setInTouchMode(true)
        try {
            answers["GET /auth/mfa/status"] = { json("{}", 503) }
            answers["POST /users/me/api-tokens"] = { refused("api_token.invalid_mfa_code") }
            val groups = runBlocking { api.groups() }
            val token = NewToken()
            show { TokenSheet(api, groups, null, "Script", token) {} }
            fill("Current password", "secret")
            click("Create", last = true)
            field("Verification code")
            ui.waitForIdle()
            field("Verification code").assertIsFocused()
        } finally { InstrumentationRegistry.getInstrumentation().resetInTouchMode() }
    }

    @Test fun anOpenProfileOutlivesANewActivity() {
        val page = @Composable { AccountScreen(api, emptyList(), SnackbarHostState(), false, {}, {}) }
        show(page)
        click("Edit profile")
        fill(text(R.string.your_name), "Another")
        ui.activityRule.scenario.recreate()
        show(page)
        assertEquals("Another", typed(text(R.string.your_name)))
    }

    @Test fun theInventoryToOpenFirstIsOneOfTheInventories() {
        show { AccountScreen(api, listOf(Group("g1", "home", "Home", "EUR", "owner")), SnackbarHostState(), false, {}, {}) }
        click("Edit profile")
        // The field opens its list on a touch.
        ui.onNode(hasText("Inventory to open first", substring = true)).performClick()
        waitFor("Home")
        ui.onNodeWithText("The one opened last").assertDoesNotExist()
    }

    @Test fun theHintAboutANewPasswordFollowsTheTwoStepSignIn() {
        answers["GET /auth/mfa/status"] = { json("""{"state":"active","backup_codes_remaining":8}""") }
        show { AccountScreen(api, emptyList(), SnackbarHostState(), false, {}, {}) }
        waitForTextPart("8")
        click("Change password")
        waitFor(text(R.string.change_password_code_hint))
    }

    @Test fun theHintAboutANewPasswordAllowsForAnUnknownTwoStepSignIn() {
        answers["GET /auth/mfa/status"] = { json("{}", 503) }
        show { AccountScreen(api, emptyList(), SnackbarHostState(), false, {}, {}) }
        click("Change password")
        waitFor(text(R.string.change_password_either_hint))
    }

    @Test fun aFirstPasswordNeedsNoPresentOne() {
        answers["GET /auth/me"] = { json("""{"id":"u1","name":"Member","email":"$EMAIL","has_password":false}""") }
        show { AccountScreen(api, emptyList(), SnackbarHostState(), false, {}, {}) }
        click("Change password")
        field("New password")
        ui.onNode(hasSetTextAction() and hasText("Current password", substring = true)).assertDoesNotExist()
    }

    @Test fun aDocumentNeedsAWebAddressWithAHost() {
        val saved = mutableListOf<String>()
        show { LinkDocumentSheet(rememberMutation(), {}) { _, url -> saved += url } }
        fill("Document URL", "https:/shop.example")
        click("Save")
        waitForTextPart(text(R.string.web_address_error))
        assertTrue(saved.isEmpty())
        fill("Document URL", "https://shop.example")
        click("Save")
        assertEquals(listOf("https://shop.example"), saved)
    }

    private companion object { const val EMAIL = "member@example.org" }
}
