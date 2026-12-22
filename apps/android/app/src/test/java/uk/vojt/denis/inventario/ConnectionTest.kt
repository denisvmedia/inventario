package uk.vojt.denis.inventario

import kotlinx.coroutines.CoroutineStart
import kotlinx.coroutines.async
import kotlinx.coroutines.delay
import kotlinx.coroutines.runBlocking
import kotlinx.coroutines.supervisorScope
import kotlinx.coroutines.withTimeout
import okhttp3.mockwebserver.Dispatcher
import okhttp3.mockwebserver.MockResponse
import okhttp3.mockwebserver.MockWebServer
import okhttp3.mockwebserver.RecordedRequest
import okhttp3.mockwebserver.SocketPolicy
import org.json.JSONObject
import org.junit.Assert.*
import org.junit.Test
import java.io.File
import java.util.concurrent.CountDownLatch
import java.util.concurrent.TimeUnit

class ConnectionTest {
    @Test fun failedScanRetainsTheSourceAndReason() = runBlocking {
        servers { a, _ ->
            val connection = Connection(endpoint(a), session("A"))
            a.enqueue(response("""{
                "data":{"id":"session","attributes":{
                    "state":"done",
                    "sources":[
                        {"status":"failed","error_code":"no_details","files":[{"title":"Receipt"}]},
                        {"status":"scanned","files":[{"title":"Invoice"}]}
                    ],
                    "candidates":[]
                }}
            }"""))
            val batch = InventoryApi(connection).batch("home", "session")
            assertEquals("done", batch.state)
            assertTrue(batch.candidates.isEmpty())
            assertEquals(listOf(BatchSourceError("no_details", listOf("Receipt"))), batch.sourceErrors)
        }
    }

    @Test fun ssoDiscoveryAndExchangeReuseTheSessionAndMfaContracts() = runBlocking {
        servers { a, _ ->
            val connection = Connection(endpoint(a))
            a.enqueue(response("""{"providers":[{"name":"oidc","display_name":"Authelia"}]}"""))
            assertEquals(SignInOptions(listOf(SignInProvider("oidc", "Authelia")), canLink = false), connection.signInOptions())
            assertEquals("/api/v1/auth/oauth/mobile/providers", a.takeRequest().path)
            a.enqueue(response("""{"mfa_required":true,"mfa_token":"challenge"}"""))
            assertEquals(LoginResult.Challenge("challenge"), connection.exchangeSignIn("grant", "verifier"))
            val challenge = a.takeRequest()
            assertEquals("/api/v1/auth/oauth/mobile/exchange", challenge.path)
            assertNull(challenge.getHeader("Cookie"))
            assertNull(challenge.getHeader("Authorization"))
            val data = JSONObject(challenge.body.readUtf8())
            assertEquals("grant", data.getString("grant"))
            assertEquals("verifier", data.getString("code_verifier"))
            a.enqueue(loginReply("B"))
            val accepted = connection.exchangeSignIn("next-grant", "next-verifier") as LoginResult.Accepted
            assertEquals("refresh-B", accepted.session.refresh)
        }
    }

    @Test fun connectingAProviderProvesTheWholeSession() = runBlocking {
        servers { a, _ ->
            val connection = Connection(endpoint(a), session("A"))
            a.enqueue(response("""{"providers":[{"name":"oidc","display_name":"Authelia"},{"name":"github","display_name":"GitHub"}],"can_link":true}"""))
            a.enqueue(response("""{"identities":[{"provider":"github","email":"me@example.com"}]}"""))
            val accounts = InventoryApi(connection).connectedAccounts()
            assertEquals(listOf(SignInProvider("github", "GitHub") to "me@example.com"), accounts.linked)
            assertEquals(listOf(SignInProvider("oidc", "Authelia")), accounts.free)
            assertTrue(accounts.canLink)
            repeat(2) { a.takeRequest() }

            a.enqueue(response("""{"provider":"oidc","email":"me@example.com"}"""))
            connection.linkProvider("grant", "verifier")
            val request = a.takeRequest()
            assertEquals("/api/v1/auth/oauth/mobile/link", request.path)
            assertEquals("Bearer access-A", request.getHeader("Authorization"))
            assertEquals("refresh_token=refresh-A", request.getHeader("Cookie"))
            assertEquals("grant", JSONObject(request.body.readUtf8()).getString("grant"))

            for ((status, expected) in listOf(400 to Failure.SsoExpired, 409 to Failure.SsoTaken, 403 to Failure.Forbidden)) {
                a.enqueue(MockResponse().setResponseCode(status).setBody("""{"error":"refused"}"""))
                assertEquals(expected, (runCatching { connection.linkProvider("grant", "verifier") }.exceptionOrNull() as AppError).failure)
            }
        }
    }

    @Test fun checkingAServerIsAnonymousAndDoesNotFollowRedirects() = runBlocking {
        servers { a, b ->
            a.enqueue(MockResponse().setResponseCode(307).addHeader("Location", b.url("/wrong")))
            val coordinator = Connections(MemoryStore())
            val failure = runCatching { coordinator.check(endpoint(a)) }.exceptionOrNull() as AppError
            assertEquals(Failure.Unexpected, failure.failure)
            assertNull(coordinator.active.value)
            val request = a.takeRequest(2, TimeUnit.SECONDS)!!
            assertEquals("/api/v1/feature-flags", request.path)
            assertNull(request.getHeader("Authorization"))
            assertNull(request.getHeader("Cookie"))
            assertEquals(0, b.requestCount)
        }
    }

    @Test fun switchingSameHostPortsCancelsUploadAndDoesNotTransferSession() = runBlocking {
        servers { a, b ->
            val start = endpoint(a)
            val store = MemoryStore(SavedConnection(start, "scope-a", session("A")))
            val coordinator = Connections(store)
            val old = coordinator.active.value!!.connection
            a.enqueue(response("""{"data":{"id":"same-item","attributes":{"name":"Server A item"}}}"""))
            assertEquals("Server A item", InventoryApi(old).item("same-group", "same-item").name)
            val file = File.createTempFile("inventory-test", ".jpg").apply { writeText("only A may receive this") }
            try {
                a.enqueue(MockResponse().setSocketPolicy(SocketPolicy.NO_RESPONSE))
                supervisorScope {
                    val upload = async { old.upload("same-group", file, "receipt.jpg", "image/jpeg") }
                    a.takeRequest(2, TimeUnit.SECONDS)!!
                    val sending = kotlinx.coroutines.withContext(kotlinx.coroutines.Dispatchers.IO) {
                        a.takeRequest(3, TimeUnit.SECONDS)
                    }!!
                    assertEquals("Bearer access-A", sending.getHeader("Authorization"))
                    assertEquals("csrf-A", sending.getHeader("X-CSRF-Token"))
                    assertTrue(sending.body.readUtf8().contains("only A may receive this"))
                    b.enqueue(response("""{"public_scan":false,"plans":false}"""))
                    val checked = coordinator.check(endpoint(b))
                    assertEquals(start, coordinator.active.value!!.connection.endpoint)
                    coordinator.select(checked)
                    assertTrue(withTimeout(3000) { runCatching { upload.await() }.isFailure })
                }
                val replay = Connections(store)
                val new = replay.active.value!!
                assertEquals(endpoint(b), new.connection.endpoint)
                assertNull(new.account)
                val access = runCatching { InventoryApi(new.connection).item("same-group", "same-item") }
                assertEquals(Failure.Expired, (access.exceptionOrNull() as AppError).failure)
                val only = b.takeRequest(2, TimeUnit.SECONDS)!!
                assertEquals("/api/v1/feature-flags", only.path)
                assertNull(only.getHeader("Authorization"))
                assertNull(only.getHeader("Cookie"))
                assertEquals(0, only.bodySize)
                assertEquals(1, b.requestCount)
                b.enqueue(loginReply("B"))
                new.connection.login("member@example.org", "fixture")
                b.takeRequest(2, TimeUnit.SECONDS)!!
                b.enqueue(response("""{"data":{"id":"same-item","attributes":{"name":"Server B item"}}}"""))
                assertEquals("Server B item", InventoryApi(new.connection).item("same-group", "same-item").name)
                val bRequest = b.takeRequest(2, TimeUnit.SECONDS)!!
                assertEquals("Bearer access-B", bRequest.getHeader("Authorization"))
                assertEquals("refresh_token=refresh-B", bRequest.getHeader("Cookie"))
            } finally { file.delete() }
        }
    }

    @Test fun expiredCoverRenewsTheLinkWithoutRefreshingTheSession() = runBlocking {
        servers { a, _ ->
            val connection = Connection(endpoint(a), session("A"))
            val path = "/api/v1/files/download/thumbnails/cover/small"
            val cover = ItemCover("cover", "$path?sig=expired", "", "")
            a.enqueue(MockResponse().setResponseCode(401))
            a.enqueue(response("""{"meta":{"signed_urls":{"cover":{"thumbnails":{"small":"$path?sig=fresh"}}}}}"""))
            a.enqueue(MockResponse().setBody("thumbnail"))

            assertEquals("thumbnail", connection.downloadCover("home", cover, CoverSize.Row) { it.body?.string() })

            val oldLink = nextRequest(a)
            assertEquals("$path?sig=expired", oldLink.path)
            assertNull(oldLink.getHeader("Authorization"))
            val renewal = nextRequest(a)
            assertEquals("/api/v1/g/home/files/cover", renewal.path)
            assertEquals("GET", renewal.method)
            assertEquals("Bearer access-A", renewal.getHeader("Authorization"))
            val freshLink = nextRequest(a)
            assertEquals("$path?sig=fresh", freshLink.path)
            assertEquals("refresh_token=refresh-A", freshLink.getHeader("Cookie"))
            assertNull(freshLink.getHeader("Authorization"))
            assertEquals(3, a.requestCount)
        }
    }

    @Test fun listedFileDownloadUsesTheServerReadLinkAndRenewsItAsAViewer() = runBlocking {
        servers { a, _ ->
            val connection = Connection(endpoint(a), session("A"))
            val path = "/api/v1/files/download/files/receipt"
            val data = JSONObject("""{
                "data":[{"id":"receipt","title":"Receipt","mime_type":"application/pdf"}],
                "meta":{"signed_urls":{"receipt":{"url":"$path?sig=expired"}}}
            }""")
            val file = Wire.files(data).single()
            a.enqueue(MockResponse().setResponseCode(401))
            a.enqueue(response("""{"meta":{"signed_urls":{"receipt":{"url":"$path?sig=fresh"}}}}"""))
            a.enqueue(MockResponse().setBody("receipt bytes"))

            assertEquals("receipt bytes", connection.download("home", file, thumbnail = false) { it.body.string() })
            assertEquals("$path?sig=expired", nextRequest(a).path)
            val renewal = nextRequest(a)
            assertEquals("/api/v1/g/home/files/receipt", renewal.path)
            assertEquals("GET", renewal.method)
            val download = nextRequest(a)
            assertEquals("$path?sig=fresh", download.path)
            assertNull(download.getHeader("Authorization"))
            assertEquals("refresh_token=refresh-A", download.getHeader("Cookie"))
            assertEquals(3, a.requestCount)
        }
    }

    @Test fun coverDownloadsRejectOtherPortsAndOriginalFiles() = runBlocking {
        servers { a, b ->
            val connection = Connection(endpoint(a), session("A"))
            val otherPort = b.url("/api/v1/files/download/thumbnails/cover/small").toString()
            val original = "/api/v1/files/download/cover"
            for (address in listOf(otherPort, original)) {
                val cover = ItemCover("cover", address, "", "")
                val failure = runCatching {
                    connection.downloadCover("home", cover, CoverSize.Row) { it.body?.string() }
                }.exceptionOrNull() as AppError
                assertEquals(Failure.Unexpected, failure.failure)
            }
            assertEquals(0, a.requestCount)
            assertEquals(0, b.requestCount)
        }
    }

    @Test fun refreshSerializesRotationAndUsesNewCsrfForWrites() = runBlocking {
        servers { a, _ ->
            val expired = Session(session("A").user, "expired", "refresh-A", "csrf-A", 0)
            a.enqueue(loginReply("B"))
            a.enqueue(response("""{"data":{"id":"same-item","attributes":{"name":"Go"}}}"""))
            a.enqueue(response("""{"data":{"id":"same-item","attributes":{"name":"Go"}}}"""))
            val connection = Connection(endpoint(a), expired)
            val first = async { connection.api("g", "home", "items", method = "POST", body = obj("ready" to true)) }
            val second = async { connection.api("g", "home", "items", method = "POST", body = obj("ready" to true)) }
            first.await()
            second.await()
            val refresh = a.takeRequest(2, TimeUnit.SECONDS)!!
            assertEquals("/api/v1/auth/refresh", refresh.path)
            assertEquals("refresh_token=refresh-A", refresh.getHeader("Cookie"))
            assertNull(refresh.getHeader("Authorization"))
            repeat(2) {
                val write = a.takeRequest(2, TimeUnit.SECONDS)!!
                assertEquals("Bearer access-B", write.getHeader("Authorization"))
                assertEquals("csrf-B", write.getHeader("X-CSRF-Token"))
            }
            assertEquals(3, a.requestCount)
        }
    }

    @Test fun signInSupportsMfaAndIgnoresDeletedLegacyCookies() = runBlocking {
        servers { a, _ ->
            a.enqueue(response("""{"mfa_required":true,"mfa_token":"challenge"}"""))
            val connection = Connection(endpoint(a))
            assertEquals(LoginResult.Challenge("challenge"), connection.login("member@example.org", "fixture"))
            a.enqueue(loginReply("A").addHeader("Set-Cookie", "refresh_token=; Path=/api/v1/auth; Max-Age=0"))
            assertTrue(connection.verify("challenge", "123456", backup = false) is LoginResult.Accepted)
            a.takeRequest(2, TimeUnit.SECONDS)!!
            val request = a.takeRequest(2, TimeUnit.SECONDS)!!
            assertEquals("/api/v1/auth/login/mfa", request.path)
            assertEquals("123456", JSONObject(request.body.readUtf8()).getString("totp_code"))
        }
    }

    @Test fun aWrongCodeIsNotTakenForAWrongPassword() = runBlocking {
        servers { a, _ ->
            repeat(2) { a.enqueue(MockResponse().setResponseCode(401)) }
            val connection = Connection(endpoint(a))
            assertEquals(Failure.Credentials, failure { connection.login("member@example.org", "fixture") })
            assertEquals(Failure.WrongCode, failure { connection.verify("challenge", "123456", backup = false) })
        }
    }

    @Test fun theOperatorHasASessionOfItsOwnThatIsNotStored() = runBlocking {
        servers { a, _ ->
            val store = MemoryStore(SavedConnection(endpoint(a), "scope", session("A")))
            val connections = Connections(store)
            connections.openBackOffice()
            val office = connections.backOffice.value!!.connection
            a.enqueue(operatorReply("old", expiresIn = 0))
            assertTrue(office.login("ops@example.org", "fixture") is LoginResult.Accepted)
            assertEquals("ops@example.org", connections.backOffice.value!!.account!!.email)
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

            assertEquals("the owner stays signed in", "A", connections.active.value!!.account!!.id)
            assertEquals("access-A", store.read()!!.session!!.access)
            a.enqueue(MockResponse().setResponseCode(204))
            connections.leaveBackOffice()
            assertEquals("/api/v1/backoffice/auth/logout", nextRequest(a).path)
            assertNull(connections.backOffice.value)
            assertEquals("A", connections.shown!!.account!!.id)
        }
    }

    @Test fun aBorrowedSessionEndsWithoutBeingRenewed() = runBlocking {
        servers { a, _ ->
            val connections = Connections(MemoryStore(SavedConnection(endpoint(a), "scope", session("A"))))
            connections.openBackOffice()
            a.enqueue(operatorReply("ops"))
            connections.backOffice.value!!.connection.login("ops@example.org", "fixture")
            a.enqueue(response("""{"user":{"id":"B","email":"member@example.org"},"access_token":"access-B","csrf_token":"csrf-B","expires_in":1800}"""))
            connections.actAs("B")
            repeat(2) { nextRequest(a) }
            val borrowed = connections.shown!!
            assertTrue(borrowed.borrowed)
            assertEquals("B", borrowed.account!!.id)

            a.enqueue(MockResponse().setResponseCode(401))
            assertEquals(Failure.Expired, failure { borrowed.connection.api("groups") })
            assertEquals("Bearer access-B", nextRequest(a).getHeader("Authorization"))
            assertEquals("nothing asks for a new session", 3, a.requestCount)
            assertNull(connections.borrowed.value)
            assertNotNull("the operator is still signed in", connections.backOffice.value!!.account)
            assertEquals("A", connections.shown!!.account!!.id)
        }
    }

    @Test fun aForgottenPinEndsTheOperatorsSessionsToo() = runBlocking {
        servers { a, _ ->
            // The owner's own session has expired, so there is nobody to sign out but the operator.
            val connections = Connections(MemoryStore(SavedConnection(endpoint(a), "scope", null)))
            connections.openBackOffice()
            a.enqueue(operatorReply("ops"))
            connections.backOffice.value!!.connection.login("ops@example.org", "fixture")
            a.enqueue(response("""{"user":{"id":"B","email":"member@example.org"},"access_token":"access-B","csrf_token":"csrf-B","expires_in":1800}"""))
            connections.actAs("B")
            repeat(2) { nextRequest(a) }

            a.enqueue(response("{}"))
            a.enqueue(MockResponse().setResponseCode(204))
            connections.signOutAll()
            assertNull(connections.borrowed.value)
            assertNull(connections.backOffice.value)
            assertNull(connections.shown!!.account)
            assertEquals("/api/v1/admin/impersonation/end", nextRequest(a).path)
            assertEquals("/api/v1/backoffice/auth/logout", nextRequest(a).path)
        }
    }

    @Test fun signingOutOrChangingTheServerEndsTheOperatorsSession() = runBlocking {
        servers { a, b ->
            val connections = Connections(MemoryStore(SavedConnection(endpoint(a), "scope", session("A"))))
            suspend fun operator() {
                connections.openBackOffice()
                a.enqueue(operatorReply("ops"))
                connections.backOffice.value!!.connection.login("ops@example.org", "fixture")
                nextRequest(a)
                a.enqueue(MockResponse().setResponseCode(204))
            }
            operator()
            a.enqueue(MockResponse().setResponseCode(204))
            connections.signOut(connections.active.value!!)
            assertEquals("/api/v1/backoffice/auth/logout", nextRequest(a).path)
            assertEquals("/api/v1/auth/logout", nextRequest(a).path)
            assertNull(connections.backOffice.value)

            operator()
            connections.select(endpoint(b))
            assertEquals("/api/v1/backoffice/auth/logout", nextRequest(a).path)
            assertNull(connections.backOffice.value)
        }
    }

    @Test fun aKeptConnectionThatDiedDoesNotFailTheNextRead() = runBlocking {
        servers { a, _ ->
            val connection = Connection(endpoint(a), session("A"))
            // The phone and the server can both drop a connection that nobody uses.
            a.enqueue(response("{}").setSocketPolicy(SocketPolicy.DISCONNECT_AT_END))
            a.enqueue(response("""{"data":[]}"""))
            connection.api("groups")
            delay(200)
            assertTrue(connection.api("groups").has("data"))
        }
    }

    @Test fun theReasonTheServerNamesIsShownAheadOfTheStatus() = runBlocking {
        servers { a, _ ->
            val connection = Connection(endpoint(a), session("A"))
            fun refuse(status: Int, body: String) = a.enqueue(response(body).setResponseCode(status))
            refuse(422, """{"errors":[{"status":"422","code":"group.last_owner"}]}""")
            refuse(501, """{"code":"backoffice.mfa_not_implemented"}""")
            refuse(409, """{"errors":[{"status":"409","code":"something.new"}]}""")
            refuse(409, "not an object")
            assertEquals(listOf(Failure.LastOwner, Failure.OperatorTwoStep, Failure.Conflict, Failure.Conflict),
                List(4) { failure { connection.api("groups") } })
        }
    }

    @Test fun failedLocalSignOutRemainsVisibleUntilItCanClearTheStoredSession() = runBlocking {
        servers { a, _ ->
            val store = MemoryStore(SavedConnection(endpoint(a), "scope", session("A")))
            val coordinator = Connections(store)
            val active = coordinator.active.value!!
            a.enqueue(MockResponse().setResponseCode(503))
            store.failWrites = true
            val error = runCatching { coordinator.signOut(active) }.exceptionOrNull() as AppError
            assertEquals(Failure.Storage, error.failure)
            assertEquals(active, coordinator.active.value)
            assertNotNull(store.read()?.session)
            assertEquals("/api/v1/auth/logout", nextRequest(a).path)
            a.enqueue(response("""{"email":"member@example.org"}"""))
            assertEquals("member@example.org", active.connection.api("auth", "me").getString("email"))
            assertEquals("/api/v1/auth/me", nextRequest(a).path)
            a.enqueue(MockResponse().setResponseCode(204))
            store.failWrites = false
            coordinator.signOut(active)
            assertNull(coordinator.active.value?.account)
            assertNull(store.read()?.session)
        }
    }

    @Test fun accountDeletionSendsTheEnteredPassword() = runBlocking {
        servers { a, _ ->
            a.enqueue(MockResponse().setResponseCode(204))
            InventoryApi(Connection(endpoint(a), session("A"))).deleteAccount("fixture-password")
            val request = a.takeRequest(2, TimeUnit.SECONDS)!!
            assertEquals("DELETE", request.method)
            assertEquals("/api/v1/auth/me", request.path)
            assertEquals("fixture-password", JSONObject(request.body.readUtf8()).getString("password"))
            assertEquals("csrf-A", request.getHeader("X-CSRF-Token"))
        }
    }

    @Test fun cancelingTheCallerKeepsTheRotatedRefreshSession() = runBlocking {
        servers { a, _ ->
            val expired = Session(session("A").user, "expired", "refresh-A", "csrf-A", 0)
            val store = MemoryStore(SavedConnection(endpoint(a), "scope", expired))
            val coordinator = Connections(store)
            val connection = coordinator.active.value!!.connection
            val release = pauseRefresh(a)
            val caller = async { connection.api("auth", "me") }
            try {
                assertEquals("/api/v1/auth/refresh", nextRequest(a).path)
                assertNull(store.read()?.session)
                caller.cancel()
            } finally { release.countDown() }
            caller.join()
            assertEquals("refresh-B", store.read()?.session?.refresh)
            connection.api("auth", "me")
            val read = a.takeRequest(2, TimeUnit.SECONDS)!!
            assertEquals("Bearer access-B", read.getHeader("Authorization"))
            assertEquals(2, a.requestCount)
        }
    }

    @Test fun aFailedRefreshWriteCannotRestoreTheConsumedToken() = runBlocking {
        servers { a, _ ->
            val expired = Session(session("A").user, "expired", "refresh-A", "csrf-A", 0)
            val store = MemoryStore(SavedConnection(endpoint(a), "scope", expired))
            val coordinator = Connections(store)
            val connection = coordinator.active.value!!.connection
            a.enqueue(loginReply("B"))
            store.failSessionWrites = true
            val error = runCatching { connection.api("auth", "me") }.exceptionOrNull() as AppError
            assertEquals(Failure.Storage, error.failure)
            assertNull(Connections(store).active.value?.account)
            a.takeRequest(2, TimeUnit.SECONDS)!!
            a.enqueue(response("{}"))
            connection.api("auth", "me")
            val read = a.takeRequest(2, TimeUnit.SECONDS)!!
            assertEquals("refresh_token=refresh-B", read.getHeader("Cookie"))
            assertEquals(2, a.requestCount)
        }
    }

    @Test fun insuranceExportRejectsPagesFromDifferentSelections() = runBlocking {
        servers { a, _ ->
            val connection = Connection(endpoint(a), session("A"))
            val group = Group("id", "home", "Home", "USD", "owner")
            fun page(id: String, total: Int, digest: String) = response(
                """{"data":[{"id":"$id","attributes":{"name":"Item"}}],"meta":{"commodities":$total,"total_pages":2,"selection_digest":"$digest"}}""",
            )

            for ((total, digest) in listOf(30 to "before", 31 to "after")) {
                a.enqueue(page("first", 31, "before"))
                a.enqueue(page("second", total, digest))
                val file = File.createTempFile("inventory-export", ".csv")
                try {
                    val error = runCatching { writeInventoryCsv(file, group, InventoryApi(connection), emptyList(), emptyList()) }
                        .exceptionOrNull() as AppError
                    assertEquals(Failure.ExportChanged, error.failure)
                    assertTrue(nextRequest(a).path!!.contains("page=1"))
                    assertTrue(nextRequest(a).path!!.contains("page=2"))
                } finally {
                    file.delete()
                }
            }
        }
    }

    @Test fun signingOutRevokesTheTokenReturnedByAnOngoingRefresh() = runBlocking {
        servers { a, _ ->
            val expired = Session(session("A").user, "expired", "refresh-A", "csrf-A", 0)
            val store = MemoryStore(SavedConnection(endpoint(a), "scope", expired))
            val coordinator = Connections(store)
            val active = coordinator.active.value!!
            val release = pauseRefresh(a)
            val reader = async { active.connection.api("auth", "me") }
            val logout = try {
                assertEquals("/api/v1/auth/refresh", nextRequest(a).path)
                async(start = CoroutineStart.UNDISPATCHED) { coordinator.signOut(active) }
            } finally { release.countDown() }
            logout.await()
            reader.join()
            val request = a.takeRequest(2, TimeUnit.SECONDS)!!
            assertEquals("/api/v1/auth/logout", request.path)
            assertEquals("refresh_token=refresh-B", request.getHeader("Cookie"))
            assertNull(store.read()?.session)
            assertNull(coordinator.active.value?.account)
        }
    }

    @Test fun anAmbiguousRefreshResponseCannotReplayTheToken() = runBlocking {
        servers { a, _ ->
            val expired = Session(session("A").user, "expired", "refresh-A", "csrf-A", 0)
            val store = MemoryStore(SavedConnection(endpoint(a), "scope", expired))
            val coordinator = Connections(store)
            val connection = coordinator.active.value!!.connection
            a.enqueue(MockResponse().setResponseCode(503).addHeader("Retry-After", "0"))
            a.enqueue(MockResponse().setResponseCode(500))
            val error = runCatching { connection.api("auth", "me") }.exceptionOrNull() as AppError
            assertEquals(Failure.Unexpected, error.failure)
            assertEquals("/api/v1/auth/refresh", a.takeRequest(2, TimeUnit.SECONDS)!!.path)
            assertEquals(1, a.requestCount)
            assertNull(store.read()?.session)
            assertNull(coordinator.active.value?.account)
        }
    }

    @Test fun aServerThatCannotBeReachedDoesNotEndTheSession() = runBlocking {
        servers { a, _ ->
            val expired = Session(session("A").user, "expired", "refresh-A", "csrf-A", 0)
            val store = MemoryStore(SavedConnection(endpoint(a), "scope", expired))
            val coordinator = Connections(store)
            a.shutdown()
            val error = runCatching { coordinator.active.value!!.connection.api("auth", "me") }.exceptionOrNull()!!
            assertEquals(Failure.Network, error.toFailure())
            assertEquals("refresh-A", store.read()?.session?.refresh)
            assertEquals("A", coordinator.active.value?.account?.id)
        }
    }

    private fun pauseRefresh(server: MockWebServer): CountDownLatch {
        val release = CountDownLatch(1)
        server.dispatcher = object : Dispatcher() {
            override fun dispatch(request: RecordedRequest): MockResponse {
                if (request.path != "/api/v1/auth/refresh") return response("{}")
                return if (release.await(10, TimeUnit.SECONDS)) loginReply("B")
                else MockResponse().setResponseCode(503)
            }
        }
        return release
    }

    private suspend fun nextRequest(server: MockWebServer): RecordedRequest =
        kotlinx.coroutines.withContext(kotlinx.coroutines.Dispatchers.IO) {
            requireNotNull(server.takeRequest(4, TimeUnit.SECONDS))
        }

    private fun endpoint(server: MockWebServer) = Endpoint.parse(server.url("/").toString(), true)
    private fun response(json: String) = MockResponse().setHeader("Content-Type", "application/json").setBody(json)
    private fun loginReply(id: String) = response("""{"user":{"id":"$id","email":"member@example.org"},"access_token":"access-$id","csrf_token":"csrf-$id","expires_in":900}""")
        .addHeader("Set-Cookie", "refresh_token=refresh-$id; HttpOnly; Path=/api/v1")
    private fun operatorReply(id: String, expiresIn: Int = 900) =
        response("""{"user":{"id":"operator","email":"ops@example.org"},"access_token":"access-$id","expires_in":$expiresIn}""")
            .addHeader("Set-Cookie", "backoffice_refresh_token=refresh-$id; HttpOnly; Path=/api/v1/backoffice")
    private suspend fun failure(work: suspend () -> Unit) = runCatching { work() }.exceptionOrNull().let { (it as AppError).failure }
    private fun session(id: String) = Session(Account(id, "Member", "member@example.org"), "access-$id",
        "refresh-$id", "csrf-$id", System.currentTimeMillis() + 999_000L)

    private suspend fun servers(work: suspend (MockWebServer, MockWebServer) -> Unit) =
        MockWebServer().use { a -> MockWebServer().use { b -> work(a, b) } }

    private class MemoryStore(private var value: SavedConnection? = null) : ConnectionStore {
        override fun read(): SavedConnection? = value
        var failWrites = false
        var failSessionWrites = false
        override fun write(value: SavedConnection) {
            if (failWrites || failSessionWrites && value.session != null) throw AppError(Failure.Storage)
            this.value = value
        }
    }
}
