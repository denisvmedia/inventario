package uk.vojt.denis.inventario

import java.util.concurrent.CountDownLatch
import java.util.concurrent.TimeUnit
import kotlinx.coroutines.launch
import kotlinx.coroutines.runBlocking
import okhttp3.mockwebserver.Dispatcher
import okhttp3.mockwebserver.MockResponse
import okhttp3.mockwebserver.MockWebServer
import okhttp3.mockwebserver.RecordedRequest
import org.junit.Assert.*
import org.junit.Test

class OperatorSessionsTest {
    /** The server renews a session only for its own public address. Behind another one the operator has to sign in again. */
    @Test fun aRenewalFromAnotherAddressEndsTheSession() = runBlocking {
        servers { a, _ ->
            val expired = Session(session("A").user, "expired", "refresh-A", "", 0)
            val store = MemoryStore(SavedConnection(endpoint(a), "scope", expired))
            val connections = Connections(store, Plane.Operator)
            a.enqueue(MockResponse().setResponseCode(403).setBody("Invalid origin"))
            assertEquals(Failure.Forbidden, failure { connections.active.value!!.connection.api("backoffice", "auth", "me") })
            assertNull(connections.active.value!!.account)
            assertNull(store.read()?.session)
            a.enqueue(operatorReply("new"))
            assertTrue(connections.active.value!!.connection.login("ops@example.org", "fixture") is LoginResult.Accepted)
        }
    }

    @Test fun theOperatorSignsInOnTheBackOfficeAndStaysSignedIn() = runBlocking {
        servers { a, _ ->
            val store = MemoryStore(SavedConnection(endpoint(a), "scope", null))
            val connections = Connections(store, Plane.Operator)
            val office = connections.active.value!!.connection
            a.enqueue(operatorReply("old", expiresIn = 0))
            assertTrue(office.login("ops@example.org", "fixture") is LoginResult.Accepted)
            assertEquals("ops@example.org", connections.active.value!!.account!!.email)
            assertEquals("/api/v1/backoffice/auth/login", nextRequest(a).path)

            // The access token is over, so the next request renews the session first.
            a.enqueue(operatorReply("new"))
            a.enqueue(response("{}"))
            office.api("admin", "tenants", method = "POST", body = obj("name" to "Office"))
            val refresh = nextRequest(a)
            assertEquals("/api/v1/backoffice/auth/refresh", refresh.path)
            assertEquals("backoffice_refresh_token=refresh-old", refresh.getHeader("Cookie"))
            assertEquals("the server renews only for its own address", a.url("/").toString().trimEnd('/'), refresh.getHeader("Origin"))
            val write = nextRequest(a)
            assertEquals("Bearer access-new", write.getHeader("Authorization"))
            assertNull(write.getHeader("X-CSRF-Token"))

            val restarted = Connections(store, Plane.Operator)
            assertEquals("platform_admin", restarted.active.value!!.account!!.role)
            a.enqueue(response("{}"))
            restarted.active.value!!.connection.api("admin", "tenants")
            assertEquals("Bearer access-new", nextRequest(a).getHeader("Authorization"))
        }
    }

    @Test fun onlyAPinKeepsTheOperatorSignedIn() = runBlocking {
        servers { a, _ ->
            val phone = MemoryStore(SavedConnection(endpoint(a), "scope", null))
            var locked = false
            val store = OperatorStore(phone) { locked }
            val connections = Connections(store, Plane.Operator)
            a.enqueue(operatorReply("ops"))
            connections.active.value!!.connection.login("ops@example.org", "fixture")
            assertNull(phone.read()!!.session)

            locked = true
            store.lockChanged()
            assertEquals("access-ops", phone.read()!!.session!!.access)
            assertEquals("access-ops", OperatorStore(phone) { true }.read()!!.session!!.access)

            locked = false
            store.lockChanged()
            assertNull(phone.read()!!.session)
            assertNotNull("the operator can go on until the app closes", connections.active.value!!.account)
        }
    }

    @Test fun aSessionThatWasStoredIsNotReadWithoutThePin() {
        val endpoint = Endpoint.parse("https://inventory.example.org")
        val phone = MemoryStore(SavedConnection(endpoint, "scope", session("ops")))
        val store = OperatorStore(phone) { false }
        assertNull(store.read()!!.session)
        assertEquals(endpoint, store.read()!!.endpoint)
        store.lockChanged()
        assertNull(phone.read()!!.session)
    }

    @Test fun aBorrowedSessionEndsWithoutBeingRenewed() = runBlocking {
        servers { a, _ ->
            val acting = actingAsMember(a)
            val borrowed = acting.active.value!!
            assertTrue(borrowed.borrowed)
            assertEquals("B", borrowed.account!!.id)

            a.enqueue(MockResponse().setResponseCode(401))
            assertEquals(Failure.Expired, failure { borrowed.connection.api("groups") })
            assertEquals("Bearer access-B", nextRequest(a).getHeader("Authorization"))
            assertEquals("nothing asks for a new session", 3, a.requestCount)
            assertNull(acting.active.value)
        }
    }

    @Test fun endingABorrowedSessionKeepsTheOperatorSignedIn() = runBlocking {
        servers { a, _ ->
            val connections = Connections(MemoryStore(SavedConnection(endpoint(a), "scope", null)), Plane.Operator)
            val acting = actingAsMember(a, connections)
            a.enqueue(response("{}"))
            acting.stop()
            val end = nextRequest(a)
            assertEquals("/api/v1/admin/impersonation/end", end.path)
            assertEquals("Bearer access-B", end.getHeader("Authorization"))
            assertNull(acting.active.value)
            assertEquals("ops@example.org", connections.active.value!!.account!!.email)
        }
    }

    @Test fun signingOutEndsBothSessions() = runBlocking {
        servers { a, _ ->
            var signedOut = 0
            val connections = Connections(MemoryStore(SavedConnection(endpoint(a), "scope", null)), Plane.Operator) { signedOut++ }
            val acting = actingAsMember(a, connections)
            a.enqueue(response("{}"))
            a.enqueue(MockResponse().setResponseCode(204))
            acting.endAll()
            assertEquals("/api/v1/admin/impersonation/end", nextRequest(a).path)
            assertEquals("/api/v1/backoffice/auth/logout", nextRequest(a).path)
            assertNull(acting.active.value)
            assertNull(connections.active.value!!.account)
            assertEquals(1, signedOut)
        }
    }

    @Test fun signingOutAlsoEndsASessionThatIsStillOpening() = runBlocking {
        servers { a, _ ->
            val connections = Connections(MemoryStore(SavedConnection(endpoint(a), "scope", null)), Plane.Operator)
            a.enqueue(operatorReply("ops"))
            connections.active.value!!.connection.login("ops@example.org", "fixture")
            nextRequest(a)
            // The user's session opens while the server is still ending the operator's.
            val leaving = CountDownLatch(1)
            val ending = CountDownLatch(1)
            a.dispatcher = object : Dispatcher() {
                override fun dispatch(request: RecordedRequest): MockResponse = when (request.path?.substringAfterLast('/')) {
                    "impersonate" -> asMember().also { leaving.await(4, TimeUnit.SECONDS) }
                    "logout" -> MockResponse().setResponseCode(204).also { leaving.countDown(); ending.await(2, TimeUnit.SECONDS) }
                    else -> response("{}").also { ending.countDown() }
                }
            }
            val acting = Acting(connections)
            val starting = launch { acting.start("B") }
            assertEquals("/api/v1/admin/users/B/impersonate", nextRequest(a).path)
            acting.endAll()
            starting.join()
            assertEquals("/api/v1/backoffice/auth/logout", nextRequest(a).path)
            val end = nextRequest(a)
            assertEquals("/api/v1/admin/impersonation/end", end.path)
            assertEquals("Bearer access-B", end.getHeader("Authorization"))
            assertNull(acting.active.value)
            assertNull(connections.active.value!!.account)
        }
    }

    @Test fun anAnswerFromSomethingElseDoesNotKeepTheBorrowedSessionOpen() = runBlocking {
        servers { a, _ ->
            val acting = actingAsMember(a)
            a.enqueue(MockResponse().setBody("<html></html>"))
            acting.stop()
            assertNull(acting.active.value)
        }
    }

    @Test fun anotherServerEndsTheOperatorsSessionOnThePreviousOne() = runBlocking {
        servers { a, b ->
            val connections = Connections(MemoryStore(SavedConnection(endpoint(a), "scope", null)), Plane.Operator)
            a.enqueue(operatorReply("ops"))
            connections.active.value!!.connection.login("ops@example.org", "fixture")
            nextRequest(a)
            a.enqueue(MockResponse().setResponseCode(204))
            connections.select(endpoint(b))
            assertEquals("/api/v1/backoffice/auth/logout", nextRequest(a).path)
            assertNull(connections.active.value!!.account)
            assertEquals(0, b.requestCount)
        }
    }

    private fun asMember() =
        response("""{"user":{"id":"B","email":"member@example.org"},"access_token":"access-B","csrf_token":"csrf-B","expires_in":1800}""")

    /** Signs an operator in and opens the app as the user B. The two requests for that are taken off the [server]. */
    private suspend fun actingAsMember(
        server: MockWebServer, connections: Connections = Connections(MemoryStore(SavedConnection(endpoint(server), "scope", null)), Plane.Operator),
    ): Acting {
        server.enqueue(operatorReply("ops"))
        connections.active.value!!.connection.login("ops@example.org", "fixture")
        server.enqueue(asMember())
        return Acting(connections).also {
            it.start("B")
            repeat(2) { nextRequest(server) }
        }
    }

    private fun operatorReply(id: String, expiresIn: Int = 900) =
        response("""{"user":{"id":"operator","email":"ops@example.org","role":"platform_admin"},"access_token":"access-$id","expires_in":$expiresIn}""")
            .addHeader("Set-Cookie", "backoffice_refresh_token=refresh-$id; HttpOnly; Path=/api/v1/backoffice")
}
