package uk.vojt.denis.inventario

import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.CoroutineStart
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.async
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.first
import kotlinx.coroutines.launch
import kotlinx.coroutines.runBlocking
import kotlinx.coroutines.supervisorScope
import kotlinx.coroutines.withContext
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
import java.util.concurrent.CopyOnWriteArrayList
import java.util.concurrent.CountDownLatch
import java.util.concurrent.TimeUnit
import java.util.concurrent.atomic.AtomicInteger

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

            for ((status, reason, expected) in listOf(
                Triple(400, "invalid_grant", Failure.SsoExpired), Triple(409, "already_linked", Failure.SsoTaken),
                Triple(409, "second_account", Failure.SsoSecondAccount), Triple(403, "impersonation", Failure.Forbidden),
            )) {
                a.enqueue(MockResponse().setResponseCode(status).setBody("""{"error":"$reason"}"""))
                assertEquals(expected, (runCatching { connection.linkProvider("grant", "verifier") }.exceptionOrNull() as AppError).failure)
            }
        }
    }

    @Test fun checkingAServerTellsAProblemOfTheServerFromAWrongAddress() = runBlocking {
        servers { a, _ ->
            for ((status, expected) in listOf(502 to Failure.Server, 500 to Failure.Server, 404 to Failure.Unexpected, 403 to Failure.Unexpected)) {
                a.enqueue(MockResponse().setResponseCode(status).setBody("<html>"))
                val failure = runCatching { Connections(MemoryStore()).check(endpoint(a)) }.exceptionOrNull() as AppError
                assertEquals("$status", expected, failure.failure)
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

    @Test fun aReadWithoutAnAnswerIsAskedAgainAndAWriteIsNot() = runBlocking {
        servers { a, _ ->
            val connection = Connection(endpoint(a), session("A"), firstWait = 300)
            a.enqueue(MockResponse().setSocketPolicy(SocketPolicy.NO_RESPONSE))
            a.enqueue(response("""{"data":{"id":"i1","attributes":{"name":"Drill"}}}"""))
            assertEquals("Drill", withTimeout(5000) { InventoryApi(connection).item("home", "i1").name })
            assertEquals(2, a.requestCount)
            a.enqueue(MockResponse().setSocketPolicy(SocketPolicy.NO_RESPONSE))
            val write = async { runCatching { connection.api("g", "home", "tags", method = "POST", body = JSONObject()) } }
            delay(1500)
            assertEquals("a write is sent one time", 3, a.requestCount)
            connection.close()
            write.cancel()
        }
    }

    @Test fun aSlowBodyIsNotCutOffByTheShortWaitForAnAnswer() = runBlocking {
        servers { a, _ ->
            val connection = Connection(endpoint(a), session("A"), firstWait = 300)
            a.enqueue(response("""{"data":{"id":"i1","attributes":{"name":"Drill"}}}""").setBodyDelay(1200, TimeUnit.MILLISECONDS))
            assertEquals("Drill", withTimeout(5000) { InventoryApi(connection).item("home", "i1").name })
            assertEquals(1, a.requestCount)
            connection.close()
        }
    }

    // parity:S13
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

            assertEquals("thumbnail", connection.downloadCover("home", cover, CoverSize.Row) { it.body.string() })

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
                    connection.downloadCover("home", cover, CoverSize.Row) { it.body.string() }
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

    /** The session of A turns out to be over, and B signs in. Only then the server refuses a call that A has sent before. */
    @Test fun aCallIsRepeatedOnlyForTheAccountThatSentIt() = runBlocking {
        val cover = ItemCover("cover", "/api/v1/files/download/thumbnails/cover/small?sig=A", "", "")
        val calls = listOf<suspend (Connection) -> Unit>(
            { it.api("g", "home", "tags", method = "POST", body = obj("label" to "of A")) },
            { it.downloadCover("home", cover, CoverSize.Row) { answer -> answer.body.string() } },
            { it.downloadBackup("home", "b1") { answer -> answer.body.string() } },
        )
        for (call in calls) servers { a, _ ->
            val connection = Connection(endpoint(a), session("A"), firstWait = 45_000)
            val arrived = CountDownLatch(1)
            val release = CountDownLatch(1)
            a.dispatcher = object : Dispatcher() {
                override fun dispatch(request: RecordedRequest): MockResponse = when {
                    request.path == "/api/v1/auth/login" -> loginReply("B")
                    request.path in setOf("/api/v1/auth/me", "/api/v1/auth/refresh") -> MockResponse().setResponseCode(401)
                    else -> {
                        arrived.countDown()
                        release.await(PATIENCE, TimeUnit.SECONDS)
                        MockResponse().setResponseCode(401)
                    }
                }
            }
            val late = async(Dispatchers.IO) { failure { call(connection) } }
            try {
                assertTrue(withContext(Dispatchers.IO) { arrived.await(PATIENCE, TimeUnit.SECONDS) })
                assertEquals(Failure.Expired, failure { connection.api("auth", "me") })
                connection.login("other@example.org", "fixture")
            } finally { release.countDown() }
            assertEquals(Failure.Expired, late.await())
            val sent = List(a.requestCount) { nextRequest(a) }
            assertEquals(listOf("/api/v1/auth/me", "/api/v1/auth/refresh", "/api/v1/auth/login"), sent.map { it.path }.takeLast(3))
            assertEquals(4, sent.size)
        }
    }

    /** A renewal that reaches the server after a change of the password would end the new session as well, so the two take turns. */
    @Test fun aSignInWaitsForARenewalThatIsUnderWay() = runBlocking {
        servers { a, _ ->
            val connection = Connection(endpoint(a), session("A"))
            val arrived = CountDownLatch(1)
            val release = CountDownLatch(1)
            val paths = CopyOnWriteArrayList<String>()
            a.dispatcher = object : Dispatcher() {
                override fun dispatch(request: RecordedRequest): MockResponse {
                    paths += request.path!!.removePrefix("/api/v1/")
                    return when (request.path) {
                        "/api/v1/auth/login" -> loginReply("New")
                        "/api/v1/auth/refresh" -> {
                            arrived.countDown()
                            release.await(PATIENCE, TimeUnit.SECONDS)
                            loginReply("Old")
                        }
                        "/api/v1/groups" -> MockResponse().setResponseCode(if (request.getHeader("Authorization") == "Bearer access-A") 401 else 200)
                        else -> response("{}")
                    }
                }
            }
            val early = async(Dispatchers.IO) { connection.api("groups") }
            try {
                assertTrue(withContext(Dispatchers.IO) { arrived.await(PATIENCE, TimeUnit.SECONDS) })
                val signIn = async(start = CoroutineStart.UNDISPATCHED) { connection.login("member@example.org", "fixture") }
                // A sign-in that does not wait is on its way now, ahead of these two.
                repeat(2) { connection.ask("forgot-password", JSONObject()) }
                assertEquals(listOf("groups", "auth/refresh", "forgot-password", "forgot-password"), paths)
                release.countDown()
                assertEquals("New", (signIn.await() as LoginResult.Accepted).session.user.id)
            } finally { release.countDown() }
            runCatching { early.await() }
        }
    }

    /** When the renewal of the session before is refused, the screen goes away together with the account. */
    @Test fun aPasswordChangeEndsWithASignIn() = runBlocking {
        val answers = listOf(loginReply("Old"), MockResponse().setResponseCode(401), MockResponse().setSocketPolicy(SocketPolicy.DISCONNECT_AFTER_REQUEST))
        for (answer in answers) servers { a, _ ->
            val store = MemoryStore(SavedConnection(endpoint(a), "scope", session("A")))
            val connections = Connections(store)
            val connection = connections.active.value!!.connection
            val arrived = CountDownLatch(1)
            val release = CountDownLatch(1)
            a.dispatcher = object : Dispatcher() {
                override fun dispatch(request: RecordedRequest): MockResponse = when (request.path) {
                    "/api/v1/auth/login" -> loginReply("New")
                    "/api/v1/auth/refresh" -> {
                        arrived.countDown()
                        release.await(PATIENCE, TimeUnit.SECONDS)
                        answer
                    }
                    "/api/v1/auth/change-password" -> response("{}").also { release.countDown() }
                    else -> MockResponse().setResponseCode(if (request.getHeader("Authorization") == "Bearer access-New") 200 else 401)
                }
            }
            val early = async(Dispatchers.IO) { runCatching { connection.api("groups") } }
            assertTrue(withContext(Dispatchers.IO) { arrived.await(PATIENCE, TimeUnit.SECONDS) })
            val screen = launch(Dispatchers.IO) { changePassword(InventoryApi(connection), "member@example.org", passwords) }
            val leaving = launch(Dispatchers.IO) {
                connections.active.first { it?.account == null }
                screen.cancel()
            }
            screen.join()
            leaving.cancel()
            assertEquals("New", connections.active.value!!.account?.id)
            assertEquals("refresh-New", store.read()?.session?.refresh)
            early.await()
            connection.api("auth", "me")
        }
    }

    @Test fun aRefusedPasswordChangeSaysWhichPasswordIsWrong() = runBlocking {
        servers { a, _ ->
            val connection = Connection(endpoint(a), session("A"))
            val common = """{"errors":[{"status":"Bad Request","code":"validation_password_common"}]}"""
            for ((status, body, expected) in listOf(
                Triple(422, "Current password is incorrect", Failure.WrongPassword), Triple(400, common, Failure.PasswordCommon),
            )) {
                a.enqueue(MockResponse().setResponseCode(status).setBody(body))
                assertEquals(expected, failure { changePassword(InventoryApi(connection), "member@example.org", passwords) })
            }
        }
    }

    /** The server ends every session of the account together with the second step. */
    @Test fun turningTwoStepOffEndsWithASignIn() = runBlocking {
        for ((code, field) in listOf("123 456" to "totp_code", "123-456" to "totp_code", "abcde-fghij" to "backup_code", "ABC234" to "backup_code")) servers { a, _ ->
            val store = MemoryStore(SavedConnection(endpoint(a), "scope", session("A")))
            val connection = Connections(store).active.value!!.connection
            a.enqueue(response("{}"))
            a.enqueue(loginReply("New"))
            turnTwoStepOff(InventoryApi(connection), "member@example.org", "old password ", code)

            val off = nextRequest(a)
            assertEquals("/api/v1/auth/mfa/disable", off.path)
            JSONObject(off.body.readUtf8()).let {
                assertEquals(setOf("password", field), it.keys().asSequence().toSet())
                assertEquals("old password ", it.getString("password"))
                assertEquals(code, it.getString(field))
            }
            val login = nextRequest(a)
            assertEquals("/api/v1/auth/login", login.path)
            JSONObject(login.body.readUtf8()).let {
                assertEquals("member@example.org", it.getString("email"))
                assertEquals("old password ", it.getString("password"))
            }
            assertEquals("refresh-New", store.read()?.session?.refresh)
        }
    }

    @Test fun twoStepThatStaysOnSaysWhyAndKeepsTheSession() = runBlocking {
        for ((body, expected) in listOf("Invalid credentials\n" to Failure.WrongPassword, "Invalid code\n" to Failure.WrongCode)) servers { a, _ ->
            val store = MemoryStore(SavedConnection(endpoint(a), "scope", session("A")))
            val connection = Connections(store).active.value!!.connection
            a.enqueue(MockResponse().setResponseCode(422).setBody(body))
            assertEquals(expected, failure { turnTwoStepOff(InventoryApi(connection), "member@example.org", "password", "123456") })
            assertEquals("no sign-in follows", 1, a.requestCount)
            assertEquals("refresh-A", store.read()?.session?.refresh)
        }
    }

    @Test fun aProfileWithoutAnInventoryToOpenFirstDoesNotMentionIt() = runBlocking {
        servers { a, _ ->
            val api = InventoryApi(Connection(endpoint(a), session("A")))
            for ((chosen, expected) in listOf("" to setOf("name"), "home" to setOf("name", "default_group_id"))) {
                a.enqueue(response("{}"))
                saveProfile(api, mapOf("name" to "Member", "default_group_id" to chosen))
                assertEquals(expected, JSONObject(nextRequest(a).body.readUtf8()).keys().asSequence().toSet())
            }
        }
    }

    @Test fun aRefusedAccountSaysWhy() = runBlocking {
        servers { a, _ ->
            val connection = Connection(endpoint(a), session("A"))
            val long = "ä".repeat(256)
            val form = mapOf("name" to " Person ", "email" to " person@example.org ", "password" to "$long ")
            a.enqueue(MockResponse().setResponseCode(403).setBody("Registrations are currently closed"))
            assertEquals(Failure.RegistrationClosed, failure { createAccount(connection, form) })
            assertEquals("nothing cuts a password", "$long ", JSONObject(a.takeRequest().body.readUtf8()).getString("password"))
            a.enqueue(MockResponse().setResponseCode(400).setBody("""{"errors":[{"code":"validation_password_personal"}]}"""))
            assertEquals(Failure.PasswordPersonal, failure { createAccount(connection, form) })
        }
    }

    private val passwords = mapOf("current_password" to "old", "new_password" to "new")

    /** The answer to the change is slow, the session ends meanwhile, and somebody signs in: another person or the same one. */
    @Test fun aPasswordChangeLeavesALaterSignInAlone() = runBlocking {
        for (later in listOf("B", "A")) servers { a, _ ->
            val connections = Connections(MemoryStore(SavedConnection(endpoint(a), "scope", session("A"))))
            val connection = connections.active.value!!.connection
            val arrived = CountDownLatch(1)
            val release = CountDownLatch(1)
            val signIns = AtomicInteger()
            a.dispatcher = object : Dispatcher() {
                override fun dispatch(request: RecordedRequest): MockResponse = when (request.path) {
                    "/api/v1/auth/login" -> loginReply(if (signIns.incrementAndGet() == 1) later else "A")
                    "/api/v1/auth/change-password" -> {
                        arrived.countDown()
                        release.await(PATIENCE, TimeUnit.SECONDS)
                        response("{}")
                    }
                    else -> MockResponse().setResponseCode(401)
                }
            }
            val change = async(Dispatchers.IO) { changePassword(InventoryApi(connection), "member@example.org", passwords) }
            try {
                assertTrue(withContext(Dispatchers.IO) { arrived.await(PATIENCE, TimeUnit.SECONDS) })
                assertEquals(Failure.Expired, failure { connection.api("groups") })
                assertTrue(connection.login("later@example.org", "fixture") is LoginResult.Accepted)
            } finally { release.countDown() }
            change.await()
            assertEquals(later, connections.active.value!!.account?.id)
            assertEquals("the later session stays", 1, signIns.get())
        }
    }

    /** The renewal of the session before can be refused while the server answers the change, or never be asked for. */
    @Test fun aPasswordChangeWithASecondStepLeavesOnlyTheCode() = runBlocking {
        for (endsEarly in listOf(false, true)) servers { a, _ ->
            val store = MemoryStore(SavedConnection(endpoint(a), "scope", session("A")))
            val connections = Connections(store)
            val connection = connections.active.value!!.connection
            val arrived = CountDownLatch(1)
            val release = CountDownLatch(1)
            a.dispatcher = object : Dispatcher() {
                override fun dispatch(request: RecordedRequest): MockResponse = when (request.path) {
                    "/api/v1/auth/login" -> response("""{"mfa_required":true,"mfa_token":"challenge"}""")
                    "/api/v1/auth/login/mfa" -> loginReply("A")
                    "/api/v1/auth/change-password" -> {
                        arrived.countDown()
                        release.await(PATIENCE, TimeUnit.SECONDS)
                        response("{}")
                    }
                    else -> MockResponse().setResponseCode(401)
                }
            }
            val change = async(Dispatchers.IO) { changePassword(InventoryApi(connection), "member@example.org", passwords) }
            try {
                assertTrue(withContext(Dispatchers.IO) { arrived.await(PATIENCE, TimeUnit.SECONDS) })
                if (endsEarly) assertEquals(Failure.Expired, failure { connection.api("groups") })
            } finally { release.countDown() }
            change.await()
            assertEquals("challenge", connection.begun.value)
            assertNull(connections.active.value!!.account)
            assertNull(store.read()!!.session)
            assertTrue("the next start says that the session is over", store.read()!!.ended)
            val requests = a.requestCount
            assertEquals(Failure.Expired, failure { connection.api("groups") })
            assertEquals("nothing goes out with the old session", requests, a.requestCount)

            assertTrue(connection.verify(connection.begun.value, "123456", backup = false) is LoginResult.Accepted)
            assertEquals("", connection.begun.value)
            assertEquals("refresh-A", store.read()?.session?.refresh)
        }
    }

    @Test fun aSignInHoldsBackNewRenewals() = runBlocking {
        servers { a, _ ->
            val expired = Session(session("A").user, "expired", "refresh-A", "csrf-A", 0)
            val renewals = AtomicInteger()
            val connection = Connection(endpoint(a), expired, refreshStarting = { renewals.incrementAndGet() })
            val arrived = CountDownLatch(1)
            val release = CountDownLatch(1)
            a.dispatcher = object : Dispatcher() {
                override fun dispatch(request: RecordedRequest): MockResponse {
                    arrived.countDown()
                    release.await(PATIENCE, TimeUnit.SECONDS)
                    return loginReply("New")
                }
            }
            val signIn = async(Dispatchers.IO) { connection.login("member@example.org", "fixture") }
            try {
                assertTrue(withContext(Dispatchers.IO) { arrived.await(PATIENCE, TimeUnit.SECONDS) })
                // The session has to be renewed first, so this call gets as far as it can before it is suspended.
                val early = async(start = CoroutineStart.UNDISPATCHED) { failure { connection.api("groups") } }
                assertEquals(0, renewals.get())
                release.countDown()
                assertEquals("New", (signIn.await() as LoginResult.Accepted).session.user.id)
                assertEquals(Failure.Expired, early.await())
            } finally { release.countDown() }
            assertEquals(0, renewals.get())
            assertEquals(1, a.requestCount)
        }
    }

    /** The person agreed to sign in, but the phone cannot keep the session. */
    @Test fun aSessionThatCannotBeStoredEndsOnTheServer() = runBlocking {
        servers { a, _ ->
            val store = MemoryStore(SavedConnection(endpoint(a), "scope", null)).apply { failSessionWrites = true }
            val connections = Connections(store)
            a.enqueue(loginReply("A"))
            a.enqueue(response("{}"))
            assertEquals(Failure.Storage, failure { connections.active.value!!.connection.login("member@example.org", "fixture") })
            assertNull(connections.active.value!!.account)
            assertEquals("/api/v1/auth/login", nextRequest(a).path)
            val end = nextRequest(a)
            assertEquals("/api/v1/auth/logout", end.path)
            assertEquals("Bearer access-A", end.getHeader("Authorization"))
        }
    }

    @Test fun callsThatWaitForARenewalShareItsFailure() = runBlocking {
        servers { a, _ ->
            val connection = Connection(endpoint(a), Session(session("A").user, "expired", "refresh-A", "csrf-A", 0))
            repeat(10) { a.enqueue(MockResponse().setResponseCode(429)) }
            val calls = List(10) { async(start = CoroutineStart.UNDISPATCHED) { failure { connection.api("groups") } } }
            assertEquals(List(10) { Failure.RateLimited }, calls.map { it.await() })
            assertEquals(1, a.requestCount)
            // A later call asks again.
            assertEquals(Failure.RateLimited, failure { connection.api("groups") })
            assertEquals(2, a.requestCount)
        }
    }

    @Test fun nobodySignsInOnAConnectionThatIsSigningOut() = runBlocking {
        servers { a, _ ->
            val connection = Connection(endpoint(a), session("A"))
            a.enqueue(loginReply("New"))
            connection.beginSignOut()
            assertTrue(runCatching { connection.login("member@example.org", "fixture") }.exceptionOrNull() is CancellationException)
            assertEquals(0, a.requestCount)
        }
    }

    /** The server counts the requests before it reads the token, so the token is still good. */
    @Test fun aServerThatAsksToSlowDownDoesNotEndTheSession() = runBlocking {
        servers { a, _ ->
            val expired = Session(session("A").user, "expired", "refresh-A", "csrf-A", 0)
            val store = MemoryStore(SavedConnection(endpoint(a), "scope", expired))
            val connections = Connections(store)
            val connection = connections.active.value!!.connection
            a.enqueue(MockResponse().setResponseCode(429).addHeader("Retry-After", "1").setBody("Rate limit exceeded. Please try again later."))
            assertEquals(Failure.RateLimited, failure { connection.api("auth", "me") })
            assertEquals("A", connections.active.value?.account?.id)
            assertEquals("refresh-A", store.read()?.session?.refresh)

            a.enqueue(loginReply("B"))
            a.enqueue(response("{}"))
            connection.api("auth", "me")
            assertEquals(listOf("/api/v1/auth/refresh", "/api/v1/auth/refresh", "/api/v1/auth/me"), List(3) { nextRequest(a).path })
        }
    }

    /** The server refuses the renewal for an account whose organization is stopped, and that is final. */
    @Test fun aRenewalThatTheServerForbidsEndsTheSession() = runBlocking {
        servers { a, _ ->
            val expired = Session(session("A").user, "expired", "refresh-A", "csrf-A", 0)
            val store = MemoryStore(SavedConnection(endpoint(a), "scope", expired))
            val connections = Connections(store)
            a.enqueue(MockResponse().setResponseCode(403))
            assertEquals(Failure.Forbidden, failure { connections.active.value!!.connection.api("auth", "me") })
            assertNull(connections.active.value?.account)
            assertNull(store.read()?.session)
        }
    }

    @Test fun aRefusalAfterARenewalUsesTheRenewedSession() = runBlocking {
        servers { a, _ ->
            val connection = Connection(endpoint(a), session("A"), firstWait = 45_000)
            val arrived = CountDownLatch(1)
            val release = CountDownLatch(1)
            a.dispatcher = object : Dispatcher() {
                override fun dispatch(request: RecordedRequest): MockResponse = when {
                    request.path == "/api/v1/auth/refresh" -> loginReply("A2")
                    request.getHeader("Authorization") == "Bearer access-A2" -> response("{}")
                    request.path == "/api/v1/groups" -> {
                        arrived.countDown()
                        release.await(PATIENCE, TimeUnit.SECONDS)
                        MockResponse().setResponseCode(401)
                    }
                    else -> MockResponse().setResponseCode(401)
                }
            }
            val late = async(Dispatchers.IO) { connection.api("groups") }
            try {
                assertTrue(withContext(Dispatchers.IO) { arrived.await(PATIENCE, TimeUnit.SECONDS) })
                connection.api("auth", "me")
            } finally { release.countDown() }
            late.await()
            val paths = List(a.requestCount) { nextRequest(a).path }
            assertEquals(1, paths.count { it == "/api/v1/auth/refresh" })
            assertEquals(5, paths.size)
        }
    }

    @Test fun signInSupportsMfaAndIgnoresDeletedLegacyCookies() = runBlocking {
        servers { a, _ ->
            a.enqueue(response("""{"mfa_required":true,"mfa_token":"challenge"}"""))
            val connection = Connection(endpoint(a))
            assertEquals(LoginResult.Challenge("challenge"), connection.login("member@example.org", "fixture"))
            assertEquals("the person has begun it", "", connection.begun.value)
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

    @Test fun anotherServerEndsTheSessionOnThePreviousOne() = runBlocking {
        servers { a, b ->
            val connections = Connections(MemoryStore(SavedConnection(endpoint(a), "scope", session("A"))))
            a.enqueue(MockResponse().setResponseCode(204))
            connections.select(endpoint(b))
            val logout = nextRequest(a)
            assertEquals("/api/v1/auth/logout", logout.path)
            assertEquals("refresh_token=refresh-A", logout.getHeader("Cookie"))
            assertEquals(endpoint(b), connections.active.value!!.connection.endpoint)
            assertNull(connections.active.value!!.account)
        }
    }

    @Test fun signingOutWaitsForAServerChange() = runBlocking {
        servers { a, b ->
            var signedOut = 0
            val connections = Connections(MemoryStore(SavedConnection(endpoint(a), "scope", session("A")))) { signedOut++ }
            val active = connections.active.value!!
            a.enqueue(MockResponse().setResponseCode(204).setHeadersDelay(500, TimeUnit.MILLISECONDS))
            val change = launch { connections.select(endpoint(b)) }
            assertEquals("/api/v1/auth/logout", nextRequest(a).path)
            connections.signOut(active)
            change.join()
            assertEquals(endpoint(b), connections.active.value!!.connection.endpoint)
            assertNull(connections.active.value!!.account)
            assertEquals(1, signedOut)
            assertEquals(1, a.requestCount)
        }
    }

    @Test fun aServerChangeThatCannotBeStoredKeepsTheSessionOpen() = runBlocking {
        servers { a, b ->
            val saved = SavedConnection(endpoint(a), "scope", session("A"))
            val store = MemoryStore(saved)
            val connections = Connections(store)
            store.failWrites = true
            assertEquals(Failure.Storage, failure { connections.select(endpoint(b)) })
            assertEquals(0, a.requestCount)
            assertEquals(saved, store.read())
            a.enqueue(response("{}"))
            connections.active.value!!.connection.api("auth", "me")
            assertEquals("/api/v1/auth/me", nextRequest(a).path)
        }
    }

    @Test fun aLateRefreshDoesNotStoreTheServerThatIsBeingLeft() = runBlocking {
        servers { a, b ->
            val expired = Session(session("A").user, "expired", "refresh-A", "csrf-A", 0)
            val store = MemoryStore(SavedConnection(endpoint(a), "scope", expired))
            val connections = Connections(store)
            val active = connections.active.value!!
            val release = pauseRefresh(a)
            val reader = async { runCatching { active.connection.api("auth", "me") } }
            val change = try {
                assertEquals("/api/v1/auth/refresh", nextRequest(a).path)
                async(start = CoroutineStart.UNDISPATCHED) { connections.select(endpoint(b)) }.also {
                    withTimeout(2000) { while (store.read()!!.endpoint != endpoint(b)) delay(5) }
                }
            } finally { release.countDown() }
            change.await()
            reader.join()
            assertEquals(SavedConnection(endpoint(b), connections.active.value!!.scope, null), store.read())
            assertEquals(endpoint(b), connections.active.value!!.connection.endpoint)
        }
    }

    @Test fun anAddressThatIsNoLongerAServerCanBeLeft() = runBlocking {
        servers { a, b ->
            val connections = Connections(MemoryStore(SavedConnection(endpoint(a), "scope", session("A"))))
            a.enqueue(MockResponse().setBody("<html></html>"))
            connections.select(endpoint(b))
            assertEquals(endpoint(b), connections.active.value!!.connection.endpoint)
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
            refuse(403, """{"errors":[{"status":"Forbidden","code":"group.owner_required"}]}""")
            refuse(501, """{"code":"backoffice.mfa_not_implemented"}""")
            refuse(409, """{"errors":[{"status":"409","code":"something.new"}]}""")
            refuse(409, "not an object")
            assertEquals(listOf(Failure.LastOwner, Failure.OwnerRole, Failure.OperatorTwoStep, Failure.Conflict, Failure.Conflict),
                List(5) { failure { connection.api("groups") } })
        }
    }

    @Test fun failedLocalSignOutRemainsVisibleUntilItCanClearTheStoredSession() = runBlocking {
        servers { a, _ ->
            val store = MemoryStore(SavedConnection(endpoint(a), "scope", session("A")))
            val coordinator = Connections(store)
            val active = coordinator.active.value!!
            store.failWrites = true
            val error = runCatching { coordinator.signOut(active) }.exceptionOrNull() as AppError
            assertEquals(Failure.Storage, error.failure)
            assertEquals(active, coordinator.active.value)
            assertNotNull(store.read()?.session)
            assertEquals(0, a.requestCount)
            a.enqueue(response("""{"email":"member@example.org"}"""))
            assertEquals("member@example.org", active.connection.api("auth", "me").getString("email"))
            assertEquals("/api/v1/auth/me", nextRequest(a).path)
            a.enqueue(MockResponse().setResponseCode(204))
            store.failWrites = false
            coordinator.signOut(active)
            assertEquals("/api/v1/auth/logout", nextRequest(a).path)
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

    @Test fun anAccountWithoutAPasswordIsDeletedWithoutOne() = runBlocking {
        servers { a, _ ->
            a.enqueue(MockResponse().setResponseCode(204))
            InventoryApi(Connection(endpoint(a), session("A"))).deleteAccount(null)
            assertEquals("{}", nextRequest(a).body.readUtf8())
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
            assertEquals(Failure.Server, error.failure)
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
}
