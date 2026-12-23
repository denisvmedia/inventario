package uk.vojt.denis.inventario

import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.Job
import kotlinx.coroutines.cancel
import kotlinx.coroutines.flow.first
import kotlinx.coroutines.runBlocking
import kotlinx.coroutines.withTimeout
import okhttp3.HttpUrl
import okhttp3.mockwebserver.MockResponse
import okhttp3.mockwebserver.MockWebServer
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test

class MobileSignInTest {
    private val callback = "${BuildConfig.APPLICATION_ID}:/oauth2redirect"

    @Test fun onlyAcceptsTheExactCallbackForTheCurrentAttempt() {
        assertEquals(MobileReturn.Grant("valid-grant"), parseMobileReturn("$callback?state=current&grant=valid-grant", "current"))
        assertNull(parseMobileReturn("$callback?state=previous&grant=valid-grant", "current"))
        assertNull(parseMobileReturn("$callback?state=current&state=current&grant=valid-grant", "current"))
        assertNull(parseMobileReturn("$callback?state=current&grant=valid-grant#fragment", "current"))
        assertNull(parseMobileReturn("${BuildConfig.APPLICATION_ID}://other/oauth2redirect?state=current&grant=valid-grant", "current"))
        assertNull(parseMobileReturn("https://example.test/oauth2redirect?state=current&grant=valid-grant", "current"))
    }

    @Test fun identifiesAnExpiredReturnAfterProcessRestart() {
        val state = "a".repeat(43)
        assertEquals(MobileReturn.Grant("valid-grant"), parseMobileReturn("$callback?state=$state&grant=valid-grant", null))
        assertNull(parseMobileReturn("$callback?state=unknown&grant=valid-grant", null))
    }

    @Test fun acceptsOnlyKnownErrorsWithNoGrant() {
        assertEquals(MobileReturn.Error(Failure.SsoCanceled), parseMobileReturn("$callback?state=current&error=canceled", "current"))
        assertNull(parseMobileReturn("$callback?state=current&error=unknown", "current"))
        assertNull(parseMobileReturn("$callback?state=current&error=canceled&grant=valid-grant", "current"))
    }

    private val oidc = SignInProvider("oidc", "Authelia")

    private class Linking(server: MockWebServer) {
        val scope = CoroutineScope(Job() + Dispatchers.Unconfined)
        val connections = Connections(MemoryStore(SavedConnection(endpoint(server), "scope", session("A"))))
        val link = MobileSignIn(connections, linking = true, scope)
        var opened: HttpUrl? = null
        val state get() = opened!!.queryParameter("state")!!

        fun start(provider: SignInProvider) = link.start(connections.active.value!!.connection, provider) { opened = it }
        suspend fun ended() = withTimeout(4000) { link.status.first { it != MobileSignInStatus.Waiting && it != MobileSignInStatus.Exchanging } }
    }

    private fun linking(work: suspend Linking.(MockWebServer) -> Unit) = runBlocking {
        MockWebServer().use { server -> Linking(server).run { try { work(server) } finally { scope.cancel() } } }
    }

    @Test fun connectingOpensTheBrowserForALinkAndReportsTheProvider() = linking { server ->
        start(oidc)
        assertEquals("/api/v1/auth/oauth/mobile/oidc/start", opened!!.encodedPath)
        assertEquals("link", opened!!.queryParameter("purpose"))
        assertEquals(MobileSignInStatus.Waiting, link.status.value)

        val first = opened
        start(SignInProvider("github", "GitHub"))
        assertEquals("a second tap keeps the open attempt", first, opened)

        server.enqueue(response("""{"provider":"oidc","email":"me@example.com"}"""))
        link.accept("$callback?state=$state&grant=valid-grant")
        assertEquals(MobileSignInStatus.Linked(oidc), ended())
        assertEquals("/api/v1/auth/oauth/mobile/link", nextRequest(server).path)
    }

    @Test fun aReturnThatNobodyWaitsForDoesNotReachTheConnectedAccounts() = linking {
        link.accept("$callback?state=${"a".repeat(43)}&grant=valid-grant")
        assertEquals(MobileSignInStatus.Idle, link.status.value)
    }

    @Test fun aReturnAfterSigningOutConnectsNothing() = linking { server ->
        start(oidc)
        server.enqueue(MockResponse().setResponseCode(204))
        connections.signOut(connections.active.value!!)
        assertEquals("/api/v1/auth/logout", nextRequest(server).path)
        server.enqueue(loginReply("B"))
        connections.active.value!!.connection.login("b@example.org", "password")
        nextRequest(server)
        link.accept("$callback?state=$state&grant=valid-grant")
        assertEquals(MobileSignInStatus.Idle, link.status.value)
        assertEquals(2, server.requestCount)
    }

    @Test fun aResultIsNotKeptForAScreenOpenedLater() = linking { server ->
        start(oidc)
        link.accept("$callback?state=$state&error=canceled")
        assertEquals(MobileSignInStatus.Failed(Failure.SsoCanceled), link.status.value)
        link.leave()
        assertEquals(MobileSignInStatus.Idle, link.status.value)

        link.watch()
        start(oidc)
        link.accept("$callback?state=$state&grant=valid-grant")
        assertEquals("/api/v1/auth/oauth/mobile/link", nextRequest(server).path)
        link.leave()
        server.enqueue(response("""{"provider":"oidc","email":"me@example.com"}"""))
        assertEquals(MobileSignInStatus.Idle, ended())
    }
}
