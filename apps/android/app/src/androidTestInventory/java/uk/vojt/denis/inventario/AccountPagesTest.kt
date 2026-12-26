package uk.vojt.denis.inventario

import androidx.activity.compose.setContent
import androidx.compose.material3.SnackbarHostState
import androidx.compose.runtime.Composable
import androidx.compose.ui.test.*
import androidx.compose.ui.unit.DpSize
import androidx.compose.ui.unit.dp
import androidx.test.espresso.Espresso
import androidx.test.ext.junit.runners.AndroidJUnit4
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

    private fun turnOn() {
        click("Set up")
        fill("Verification code", "123456")
        click("Turn on")
    }

    @Test fun theInventoryToOpenFirstIsOneOfTheInventories() {
        show { AccountScreen(api, listOf(Group("g1", "home", "Home", "EUR", "owner")), SnackbarHostState(), false, {}, {}) }
        click("Edit profile")
        // The field opens its list on a touch.
        ui.onNode(hasText("Inventory to open first", substring = true)).performClick()
        waitFor("Home")
        ui.onNodeWithText("The one opened last").assertDoesNotExist()
    }

    private companion object { const val EMAIL = "member@example.org" }
}
