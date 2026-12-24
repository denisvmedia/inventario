package uk.vojt.denis.inventario

import java.util.concurrent.TimeUnit
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import okhttp3.mockwebserver.MockResponse
import okhttp3.mockwebserver.MockWebServer
import okhttp3.mockwebserver.RecordedRequest

// What the tests of the sessions share.

/** How many seconds a test waits for something that has to happen. It takes a while on a busy machine. */
internal const val PATIENCE = 60L

internal suspend fun nextRequest(server: MockWebServer): RecordedRequest =
    withContext(Dispatchers.IO) { requireNotNull(server.takeRequest(4, TimeUnit.SECONDS)) }

internal fun endpoint(server: MockWebServer) = Endpoint.parse(server.url("/").toString(), true)
internal fun response(json: String) = MockResponse().setHeader("Content-Type", "application/json").setBody(json)
internal fun loginReply(id: String) = response("""{"user":{"id":"$id","email":"member@example.org"},"access_token":"access-$id","csrf_token":"csrf-$id","expires_in":900}""")
    .addHeader("Set-Cookie", "refresh_token=refresh-$id; HttpOnly; Path=/api/v1")
internal suspend fun failure(work: suspend () -> Unit) = runCatching { work() }.exceptionOrNull().let { (it as AppError).failure }
internal fun session(id: String) = Session(Account(id, "Member", "member@example.org"), "access-$id",
    "refresh-$id", "csrf-$id", System.currentTimeMillis() + 999_000L)

internal suspend fun servers(work: suspend (MockWebServer, MockWebServer) -> Unit) =
    MockWebServer().use { a -> MockWebServer().use { b -> work(a, b) } }

internal class MemoryStore(private var value: SavedConnection? = null) : ConnectionStore {
    override fun read(): SavedConnection? = value
    var failWrites = false
    var failSessionWrites = false
    override fun write(value: SavedConnection) {
        if (failWrites || failSessionWrites && value.session != null) throw AppError(Failure.Storage)
        this.value = value
    }
}
