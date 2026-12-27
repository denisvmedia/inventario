package uk.vojt.denis.inventario

import androidx.activity.compose.setContent
import androidx.compose.runtime.Composable
import java.util.concurrent.ConcurrentLinkedQueue
import okhttp3.mockwebserver.Dispatcher
import okhttp3.mockwebserver.MockResponse
import okhttp3.mockwebserver.MockWebServer
import okhttp3.mockwebserver.RecordedRequest
import org.junit.After
import org.junit.Before

internal const val EMAIL = "member@example.org"

/** Single pages against a server that refuses what the test wants it to refuse. */
internal abstract class PagesTest : SmokeTest() {
    private val server = MockWebServer()
    protected lateinit var connection: Connection
    protected val api get() = InventoryApi(connection)

    /** The answers that differ from the usual ones, by the end of the path. */
    protected val answers = mutableMapOf<String, () -> MockResponse>()
    protected val asked = ConcurrentLinkedQueue<Pair<String, String>>()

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

    protected fun json(text: String, status: Int = 200) =
        MockResponse().setResponseCode(status).setHeader("Content-Type", "application/json").setBody(text)
    protected fun refused(code: String, status: Int = 422) = json("""{"errors":[{"code":"$code"}]}""", status)
    protected fun text(id: Int, vararg details: Any) = ui.activity.getString(id, *details)
    protected fun show(content: @Composable () -> Unit) = ui.activityRule.scenario.onActivity { it.setContent { InventarioTheme(content) } }
}
