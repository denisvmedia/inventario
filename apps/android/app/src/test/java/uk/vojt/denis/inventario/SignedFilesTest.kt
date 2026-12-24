package uk.vojt.denis.inventario

import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.runBlocking
import okhttp3.mockwebserver.Dispatcher
import okhttp3.mockwebserver.MockResponse
import okhttp3.mockwebserver.MockWebServer
import okhttp3.mockwebserver.RecordedRequest
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import java.util.concurrent.CopyOnWriteArrayList

/** Backups and the archive of an account: the app asks for a signed address and reads the file there. */
class SignedFilesTest {
    private class Kind(val asks: String, val answer: (String) -> String, val link: String, val read: suspend (Connection) -> String)

    private val kinds = listOf(
        Kind("GET /api/v1/g/home/exports/b1/signed-url", { """{"id":"f1","type":"urls","attributes":{"url":"$it"}}""" },
            "/api/v1/files/download/files/f1") { it.downloadBackup("home", "b1") { answer -> answer.body.string() } },
        Kind("POST /api/v1/users/me/data-exports/e1/download-url", { """{"url":"$it","expires_at":"2027-01-01T00:00:00Z"}""" },
            "/api/v1/data-exports/e1") { it.downloadDataExport("e1") { answer -> answer.body.string() } },
    )

    /** A server that answers with [reply] and has seen [requests]. */
    private class Watched(server: MockWebServer, reply: (request: RecordedRequest, line: String) -> MockResponse) {
        val requests = CopyOnWriteArrayList<RecordedRequest>()
        val lines get() = requests.map { "${it.method} ${it.path}" }

        init {
            server.dispatcher = object : Dispatcher() {
                override fun dispatch(request: RecordedRequest): MockResponse {
                    requests += request
                    return reply(request, "${request.method} ${request.path}")
                }
            }
        }
    }

    private val refused get() = MockResponse().setResponseCode(401)

    @Test fun aServerUnderAPathGivesItsFiles() = runBlocking {
        for (kind in kinds) servers { a, _ ->
            val watched = Watched(a) { _, line ->
                when (line) {
                    kind.asks.replace("/api/", "/inventory/api/") -> response(kind.answer("${kind.link}?sig=1"))
                    "GET /inventory${kind.link}?sig=1" -> MockResponse().setBody("content")
                    else -> MockResponse().setResponseCode(404)
                }
            }
            val connection = Connection(Endpoint.parse(a.url("/inventory").toString(), true), session("A"))
            assertEquals("content", kind.read(connection))
            assertEquals(2, watched.lines.size)
            val file = watched.requests.last()
            assertNull(file.getHeader("Authorization"))
            assertEquals("refresh_token=refresh-A", file.getHeader("Cookie"))
        }
    }

    @Test fun aRefusedAddressIsAskedForAgainWithoutARenewal() = runBlocking {
        for (kind in kinds) servers { a, _ ->
            var asked = 0
            val watched = Watched(a) { _, line ->
                when (line) {
                    kind.asks -> response(kind.answer("${kind.link}?sig=${++asked}"))
                    "GET ${kind.link}?sig=2" -> MockResponse().setBody("content")
                    else -> refused
                }
            }
            assertEquals("content", kind.read(Connection(endpoint(a), session("A"))))
            assertEquals(listOf(kind.asks, "GET ${kind.link}?sig=1", kind.asks, "GET ${kind.link}?sig=2"), watched.lines)
        }
    }

    @Test fun aSecondRefusalIsTheAnswerAndTheSessionStays() = runBlocking {
        for (kind in kinds) servers { a, _ ->
            val watched = Watched(a) { _, line ->
                when (line) {
                    kind.asks -> response(kind.answer("${kind.link}?sig=1"))
                    "GET /api/v1/auth/me" -> response("{}")
                    else -> refused
                }
            }
            // The server does not renew this session, so an attempt to do it would end it.
            val connection = Connection(endpoint(a), Session(session("A").user, "access-A", "", "csrf-A", Long.MAX_VALUE))
            assertEquals(Failure.Credentials, failure { kind.read(connection) })
            assertEquals(listOf(kind.asks, "GET ${kind.link}?sig=1", kind.asks, "GET ${kind.link}?sig=1"), watched.lines)
            connection.api("auth", "me")
        }
    }

    /** The address is good only with the refresh token of the session that got it. */
    @Test fun theSessionThatGetsTheAddressReadsTheFile() = runBlocking {
        for (kind in kinds) servers { a, _ ->
            val watched = Watched(a) { request, line ->
                when {
                    line == "POST /api/v1/auth/refresh" -> loginReply("A2")
                    request.getHeader("Cookie") != "refresh_token=refresh-A2" -> refused
                    line == kind.asks -> response(kind.answer("${kind.link}?sig=1"))
                    else -> MockResponse().setBody("content")
                }
            }
            assertEquals("content", kind.read(Connection(endpoint(a), session("A"))))
            assertEquals(listOf(kind.asks, "POST /api/v1/auth/refresh", kind.asks, "GET ${kind.link}?sig=1"), watched.lines)
        }
    }

    @Test fun signingOutStopsADownloadThatWaitsForItsAddress() = runBlocking {
        for (kind in kinds) servers { a, _ ->
            val connection = Connection(endpoint(a), session("A"))
            val watched = Watched(a) { _, _ ->
                connection.beginSignOut()
                response(kind.answer("${kind.link}?sig=1"))
            }
            assertTrue(runCatching { kind.read(connection) }.exceptionOrNull() is CancellationException)
            assertEquals(listOf(kind.asks), watched.lines)
        }
    }

    @Test fun aFileComesOnlyFromItsPlaceOnThisServer() = runBlocking {
        for (kind in kinds) servers { a, b ->
            val elsewhere = listOf(b.url(kind.link).toString(), "//localhost:${b.port}${kind.link}", "/api/v1/auth/me",
                "${kind.link}/../../../auth/me", kinds.first { it !== kind }.link)
            for (link in elsewhere) {
                val watched = Watched(a) { _, _ -> response(kind.answer("$link?sig=1")) }
                assertEquals(link, Failure.Unexpected, failure { kind.read(Connection(endpoint(a), session("A"))) })
                assertEquals(link, listOf(kind.asks), watched.lines)
            }
            assertEquals(0, b.requestCount)
        }
    }

    @Test fun anAddressWithoutASignatureStillRenewsTheSession() = runBlocking {
        servers { a, _ ->
            val watched = Watched(a) { request, line ->
                when {
                    line == "POST /inventory/api/v1/auth/refresh" -> loginReply("A2")
                    request.getHeader("Authorization") == "Bearer access-A2" -> MockResponse().setBody("photo")
                    else -> refused
                }
            }
            val connection = Connection(Endpoint.parse(a.url("/inventory").toString(), true), session("A"))
            assertEquals("photo", connection.fetch("auth", "me", "avatar") { it.body.string() })
            val photo = "GET /inventory/api/v1/auth/me/avatar"
            assertEquals(listOf(photo, "POST /inventory/api/v1/auth/refresh", photo), watched.lines)
        }
    }
}
