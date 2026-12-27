package uk.vojt.denis.inventario

import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.CoroutineStart
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.ExperimentalCoroutinesApi
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.async
import kotlinx.coroutines.cancel
import kotlinx.coroutines.cancelAndJoin
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.first
import kotlinx.coroutines.launch
import kotlinx.coroutines.newSingleThreadContext
import kotlinx.coroutines.runBlocking
import kotlinx.coroutines.withContext
import kotlinx.coroutines.withTimeout
import okhttp3.mockwebserver.Dispatcher
import okhttp3.mockwebserver.MockResponse
import okhttp3.mockwebserver.MockWebServer
import okhttp3.mockwebserver.RecordedRequest
import okhttp3.mockwebserver.SocketPolicy
import org.junit.Assert.*
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder
import java.util.concurrent.CopyOnWriteArrayList
import java.util.concurrent.CountDownLatch
import java.util.concurrent.TimeUnit
import java.util.concurrent.atomic.AtomicInteger
import java.util.concurrent.atomic.AtomicReference

@OptIn(ExperimentalCoroutinesApi::class, kotlinx.coroutines.DelicateCoroutinesApi::class)
class UploadQueueTest {
    @get:Rule val temporary = TemporaryFolder()
    private val uploaded = """{"id":"file-1","type":"files","attributes":{"path":"photo","mime_type":"image/jpeg","type":"image"}}"""

    /** The time that the queues of [queues] see, in milliseconds. */
    private var clock = 0L

    /** What makes the server take a file. The queues of [queues] call it. */
    private var ready: suspend (StagedFile) -> StagedFile = { it }

    /** Runs [work] on one thread, as the app does. */
    private fun queues(work: suspend (server: MockWebServer, target: UploadTarget, open: () -> UploadQueue) -> Unit) = runBlocking {
        MockWebServer().use { server ->
            val session = Session(Account("A", "Member", "member@example.org"), "access", "refresh", "csrf", System.currentTimeMillis() + 999_000L)
            val endpoint = Endpoint.parse(server.url("/").toString(), true)
            val active = Active(Connection(endpoint, session), session.user, "scope")
            newSingleThreadContext("main").use { main ->
                val scope = CoroutineScope(SupervisorJob() + main)
                try {
                    withContext(main) {
                        work(server, UploadTarget(active.mediaKey(), "home", "item-1")) { UploadQueue(temporary.root, scope, { clock }, { ready(it) }) { active } }
                    }
                } finally { scope.cancel() }
            }
        }
    }

    private val picture = java.security.MessageDigest.getInstance("SHA-256").digest("picture".toByteArray()).joinToString("") { "%02x".format(it) }
    private fun photo() = StagedFile(java.io.File.createTempFile("photo-", ".jpg").apply { writeText("picture") }, "Bike.jpg", "image/jpeg")
    private suspend fun until(ready: () -> Boolean) = withTimeout(PATIENCE * 1000) { while (!ready()) delay(10) }
    private fun ok(json: String = "{}") = MockResponse().setHeader("Content-Type", "application/json").setBody(json)

    @Test fun aFailedFileStaysUntilTheServerHasIt() = queues { server, target, open ->
        server.enqueue(MockResponse().setResponseCode(500))
        val source = photo()
        val first = open()
        first.add(target, listOf(source))
        until { first.of(target.account, "home").single().failure != null }
        assertFalse("the queue has taken the file over", source.file.exists())
        assertEquals("picture", first.of(target.account, "home").single().file!!.file.readText())
        server.takeRequest()

        // The app was closed and opened again.
        val second = open()
        val kept = second.of(target.account, "home").single()
        assertEquals(target, kept.target)
        assertEquals("Bike.jpg", kept.file!!.title)
        server.enqueue(ok("""{"data":[]}"""))
        server.enqueue(ok(uploaded))
        server.enqueue(MockResponse().setResponseCode(500))
        second.retry(listOf(kept))
        until { kept.failure != null }
        assertTrue("it asks first whether the file has arrived", server.takeRequest().path!!.contains("/files?"))
        assertTrue(server.takeRequest().path!!.endsWith("/uploads/file"))
        assertTrue(server.takeRequest().path!!.endsWith("/files/file-1/links"))

        // The server has the file, so it is only linked again.
        val third = open()
        server.enqueue(ok())
        third.retry(third.of(target.account, "home"))
        until { third.finished == 1 }
        assertTrue(server.takeRequest().path!!.endsWith("/files/file-1/links"))
        assertEquals(0, third.size)
        assertEquals("nothing stays on the phone", 0, temporary.root.listFiles()!!.size)
    }

    @Test fun aLostAnswerDoesNotMakeASecondFile() = queues { server, target, open ->
        server.enqueue(MockResponse().setSocketPolicy(SocketPolicy.DISCONNECT_AFTER_REQUEST))
        val first = open()
        first.add(target, listOf(photo()))
        until { first.of(target.account, "home").single().failure == Failure.Network }
        server.takeRequest()

        // Not the file that arrived: one of another item, another picture, and one that was there long before.
        val sum = "0a0ae9f2a6772942557ab5355d76af442f8f65e01f0a0ae9f2a6772942557ab5"
        val now = java.time.Instant.now()
        server.enqueue(ok("""{"data":[
            {"id":"used","attributes":{"sha256":"$picture","links":[{"id":"l","entity_type":"commodity","entity_id":"item-9"}],"created_at":"$now"}},
            {"id":"other","attributes":{"sha256":"$sum","created_at":"$now"}},
            {"id":"old","attributes":{"sha256":"$picture","created_at":"${now.minusSeconds(3600)}"}},
            {"id":"arrived","attributes":{"sha256":"$picture","created_at":"$now"}}]}"""))
        server.enqueue(ok())
        val second = open()
        second.retry(second.of(target.account, "home"))
        until { second.finished == 1 }
        assertTrue(server.takeRequest().path!!.contains("/files?"))
        assertTrue("the file is linked, not sent", server.takeRequest().path!!.endsWith("/files/arrived/links"))
        assertEquals(0, second.size)
    }

    @Test fun anUploadDoesNotTakeTheFileOfAnotherOne() = queues { server, target, open ->
        val queue = open()
        val second = target.copy(item = "item-2")
        // The first file arrives but cannot be attached. The answer about the second one is lost.
        server.enqueue(ok(uploaded))
        server.enqueue(MockResponse().setResponseCode(500))
        server.enqueue(MockResponse().setSocketPolicy(SocketPolicy.DISCONNECT_AFTER_REQUEST))
        queue.add(target, listOf(photo()))
        queue.add(second, listOf(photo()))
        until { queue.of(target.account, "home").all { it.failure != null } }
        repeat(3) { server.takeRequest() }

        server.enqueue(ok("""{"data":[{"id":"file-1","attributes":{"sha256":"$picture","created_at":"${java.time.Instant.now()}"}}]}"""))
        server.enqueue(ok(uploaded.replace("file-1", "file-2")))
        server.enqueue(ok())
        queue.retry(queue.of(target.account, "home").filter { it.target == second })
        until { queue.finished == 1 }
        assertTrue(server.takeRequest().path!!.contains("/files?"))
        assertTrue(server.takeRequest().path!!.endsWith("/uploads/file"))
        assertTrue(server.takeRequest().path!!.endsWith("/files/file-2/links"))
        assertEquals(listOf(target), queue.of(target.account, "home").map(Upload::target))
    }

    @Test fun aFileThatNeverLeftIsSentWithoutASearch() = queues { server, target, open ->
        val address = server.port
        server.shutdown()
        val queue = open()
        queue.add(target, listOf(photo()))
        until { queue.of(target.account, "home").single().failure == Failure.Network }
        MockWebServer().use { back ->
            back.start(address)
            back.enqueue(ok(uploaded))
            back.enqueue(ok())
            queue.retry(queue.of(target.account, "home"))
            until { queue.finished == 1 }
            assertTrue(back.takeRequest().path!!.endsWith("/uploads/file"))
        }
    }

    @Test fun aPhotoOfADocumentGoesToTheDocuments() = queues { server, target, open ->
        repeat(5) { server.enqueue(ok(if (it == 0 || it == 2) uploaded else "{}")) }
        val queue = open()
        queue.add(target, listOf(photo().copy(document = true)))
        until { queue.of(target.account, "home").isEmpty() }
        server.takeRequest()
        val toItem = server.takeRequest().body.readUtf8()
        assertTrue(toItem, "\"entity_type\":\"commodity\"" in toItem && "\"meta\":\"documents\"" in toItem)

        // A place has one set of files, so the file says itself that it is a document.
        queue.add(target.copy(item = "area-1", kind = "area"), listOf(photo().copy(document = true)))
        until { queue.of(target.account, "home").isEmpty() }
        server.takeRequest()
        val toArea = server.takeRequest().body.readUtf8()
        assertTrue(toArea, "\"entity_type\":\"area\"" in toArea && "\"meta\":\"files\"" in toArea)
        val filed = server.takeRequest()
        assertEquals("PUT", filed.method)
        val text = filed.body.readUtf8()
        assertTrue(text, "\"category\":\"documents\"" in text)
        // The person may have named the file in the meantime.
        assertFalse(text, "\"title\"" in text || "\"tags\"" in text)
    }

    @Test fun aServerThatCannotChangeTheCategoryStillTakesTheFile() = queues { server, target, open ->
        server.enqueue(ok(uploaded))
        server.enqueue(ok())
        server.enqueue(MockResponse().setResponseCode(422))
        val queue = open()
        queue.add(target.copy(item = "area-1", kind = "area"), listOf(photo().copy(document = true)))
        until { queue.of(target.account, "home").isEmpty() }
        assertEquals(3, server.requestCount)
    }

    @Test fun aRestartKeepsWhereAFileGoes() = queues { server, target, open ->
        server.enqueue(MockResponse().setResponseCode(500))
        val place = target.copy(item = "location-1", kind = "location")
        val first = open()
        first.add(place, listOf(photo().copy(document = true)))
        until { first.of(target.account, "home").single().failure != null }
        val kept = open().of(target.account, "home").single()
        assertEquals(place, kept.target)
        assertTrue(kept.file!!.document)
    }

    @Test fun oneBadFileDoesNotStopTheOthers() = queues { server, target, open ->
        server.enqueue(MockResponse().setResponseCode(413))
        repeat(2) { server.enqueue(ok(uploaded)); server.enqueue(ok()) }
        val queue = open()
        queue.add(target, List(3) { photo() })
        until { queue.finished == 1 }
        assertEquals(listOf(Failure.TooLarge), queue.of(target.account, "home").map(Upload::failure))
        queue.discard(queue.of(target.account, "home"))
        assertEquals(0, temporary.root.listFiles()!!.size)
    }

    @Test fun aFileThatTheServerRefusesForItsTypeSaysSo() = queues { server, target, open ->
        server.enqueue(MockResponse().setResponseCode(422).setBody("""{"errors":[{"status":"Unprocessable Entity"}]}"""))
        server.enqueue(MockResponse().setResponseCode(422))
        val queue = open()
        queue.add(target, listOf(photo()))
        queue.add(target.copy(item = "", backup = true), listOf(photo()))
        until { queue.of(target.account).all { it.failure != null } }
        assertEquals(List(2) { R.string.upload_refused }, queue.of(target.account).map { it.note() })
    }

    @Test fun aPhotoThatWaitsInAFormatOfThePhoneIsConvertedBeforeItGoes() = queues { server, target, open ->
        server.enqueue(MockResponse().setResponseCode(422))
        val old = open()
        old.add(target, listOf(photo().copy(title = "Bike.heic", mime = "image/heic", document = true)))
        until { old.of(target.account).single().failure != null }
        server.takeRequest()

        ready = { StagedFile(temporary.newFile("converted").apply { writeText("jpeg") }, "Bike.jpg", "image/jpeg", it.document) }
        server.enqueue(MockResponse().setResponseCode(500))
        val queue = open()
        queue.resume()
        val upload = queue.of(target.account).single()
        until { upload.failure != null }
        val sent = server.takeRequest()
        assertTrue("the server never had this file, so nobody asks for it", sent.path!!.endsWith("/uploads/file"))
        val body = sent.body.readUtf8()
        assertTrue(body, body.contains("filename=\"Bike.jpg\"") && body.contains("Content-Type: image/jpeg") && body.contains("jpeg\r\n"))

        // What is on the phone now is the JPEG, also after the next start.
        val kept = open().of(target.account).single().file!!
        assertEquals(listOf("Bike.jpg", "image/jpeg", "jpeg", true), listOf(kept.title, kept.mime, kept.file.readText(), kept.document))
        assertEquals(2, temporary.root.listFiles()!!.size)
    }

    /** The storage can be full when the record changes. The photo and what is known about it have to stay as they were. */
    @Test fun aRecordThatCannotBeWrittenLeavesTheOldOne() = queues { server, target, open ->
        server.enqueue(MockResponse().setResponseCode(422))
        val old = open()
        old.add(target, listOf(photo().copy(title = "Bike.heic", mime = "image/heic")))
        until { old.of(target.account).single().failure != null }

        ready = { StagedFile(temporary.newFile("converted"), "Bike.jpg", "image/jpeg") }
        val queue = open()
        // A folder in the place of the new record makes the writing fail.
        assertTrue(java.io.File(temporary.root, "${queue.of(target.account).single().id}.draft").mkdir())
        queue.resume()
        until { queue.of(target.account).single().failure == Failure.Storage }
        assertEquals("nothing was sent after the first try", 1, server.requestCount)
        assertFalse("the photo that has no record is gone", java.io.File(temporary.root, "converted").exists())

        val kept = open().of(target.account).single().file!!
        assertEquals(listOf("Bike.heic", "image/heic", "picture"), listOf(kept.title, kept.mime, kept.file.readText()))
    }

    @Test fun aPhotoThatThePhoneCannotConvertIsNotSent() = queues { server, target, open ->
        ready = { throw AppError(Failure.PhotoUnreadable) }
        val queue = open()
        queue.add(target, listOf(photo()))
        val upload = queue.of(target.account).single()
        until { upload.failure != null }
        assertEquals(R.string.photo_unreadable, upload.note())
        assertEquals(0, server.requestCount)
        queue.discard(listOf(upload))
        assertEquals(0, temporary.root.listFiles()!!.size)
    }

    @Test fun aPhotoThatIsDiscardedWhileItIsConvertedLeavesNothing() = queues { server, target, open ->
        val queue = open()
        ready = {
            queue.discard(queue.of(target.account))
            StagedFile(temporary.newFile("converted"), "Bike.jpg", "image/jpeg")
        }
        queue.add(target, listOf(photo()))
        until { temporary.root.listFiles()!!.isEmpty() }
        assertEquals(0, queue.size)
        assertEquals(0, server.requestCount)
    }

    /** The session of A ends while the file is on its way, and B signs in on the same connection before the next call. */
    // parity:S13
    @Test fun anUploadGoesOnOnlyInTheSignInItStartedWith() = runBlocking {
        MockWebServer().use { server ->
            val connections = Connections(MemoryStore(SavedConnection(endpoint(server), "scope", session("A"))))
            val connection = connections.active.value!!.connection
            val target = UploadTarget(connections.active.value!!.mediaKey(), "home", "item-1")
            val arrived = CountDownLatch(1)
            val release = CountDownLatch(1)
            val account = AtomicReference("B")
            val requests = CopyOnWriteArrayList<RecordedRequest>()
            server.dispatcher = object : Dispatcher() {
                override fun dispatch(request: RecordedRequest): MockResponse {
                    requests += request
                    return when (request.path) {
                        "/api/v1/auth/login" -> loginReply(account.get())
                        "/api/v1/auth/me", "/api/v1/auth/refresh" -> MockResponse().setResponseCode(401)
                        "/api/v1/g/home/uploads/file" -> {
                            arrived.countDown()
                            release.await(PATIENCE, TimeUnit.SECONDS)
                            ok(uploaded)
                        }
                        else -> ok()
                    }
                }
            }
            newSingleThreadContext("main").use { main ->
                val scope = CoroutineScope(SupervisorJob() + main)
                try {
                    withContext(main) {
                        val queue = UploadQueue(temporary.root, scope) { connections.active.value }
                        queue.add(target, listOf(photo()))
                        try {
                            assertTrue(withContext(Dispatchers.IO) { arrived.await(PATIENCE, TimeUnit.SECONDS) })
                            assertEquals(Failure.Expired, failure { connection.api("auth", "me") })
                            connection.login("other@example.org", "fixture")
                        } finally { release.countDown() }
                        until { queue.size == 0 || queue.of(target.account).single().failure != null }
                        assertEquals("B sends nothing for A", emptyList<String>(), requests.filter { it.getHeader("Authorization") == "Bearer access-B" }.map { it.path })
                        val kept = queue.of(target.account).single()
                        assertEquals(Failure.Expired, kept.failure)
                        assertEquals("picture", kept.file!!.file.readText())
                        queue.resume()
                        assertEquals("the file waits for A", emptyList<Upload>(), queue.of(connections.active.value!!.mediaKey()))

                        // The server has the file already, so A only attaches it.
                        account.set("A")
                        connection.login("member@example.org", "fixture")
                        val before = requests.size
                        queue.resume()
                        until { queue.finished == 1 }
                        assertEquals(listOf("/api/v1/g/home/files/file-1/links"), requests.drop(before).map { it.path })
                        assertEquals(0, temporary.root.listFiles()!!.size)
                    }
                } finally { scope.cancel() }
            }
        }
    }

    /** Two files of A wait on this phone. The session of A is over, unless there is a [session]. */
    private fun waiting(session: Session? = null, prepare: (MockWebServer) -> Unit = {}, work: suspend CoroutineScope.(MockWebServer, OtherAccount, Connections, UploadQueue) -> Unit) = runBlocking {
        MockWebServer().use { server ->
            prepare(server)
            var queue: UploadQueue? = null
            val asker = OtherAccount { queue!! }
            val connections = Connections(MemoryStore(SavedConnection(endpoint(server), "scope", session)), admits = asker::admits)
            queue = UploadQueue(temporary.root, this, { clock }) { connections.active.value }
            queue.add(UploadTarget("scope-A", "home", "item-1"), listOf(photo(), photo()))
            work(server, asker, connections, queue)
        }
    }

    @Test fun anotherAccountSignsInOnlyAfterTheLossOfFilesIsAccepted() = waiting { server, asker, connections, queue ->
        val connection = connections.active.value!!.connection
        repeat(2) { server.enqueue(loginReply("B")); server.enqueue(ok()) }
        val declined = async { connection.login("other@example.org", "fixture") }
        val question = withTimeout(PATIENCE * 1000) { asker.question.first { it != null }!! }
        assertEquals(2, question.files)
        assertNull("nobody is signed in before the answer", connections.active.value!!.account)
        question.answer(false)
        assertEquals(LoginResult.Declined, declined.await())
        assertNull(connections.active.value!!.account)
        assertNull(asker.question.value)
        assertEquals("the files wait for A", 2, queue.size)
        assertEquals("/api/v1/auth/login", nextRequest(server).path)
        val end = nextRequest(server)
        assertEquals("/api/v1/auth/logout", end.path)
        assertEquals("Bearer access-B", end.getHeader("Authorization"))

        val accepted = async { connection.login("other@example.org", "fixture") }
        withTimeout(PATIENCE * 1000) { asker.question.first { it != null }!! }.answer(true)
        assertTrue(accepted.await() is LoginResult.Accepted)
        assertEquals("B", connections.active.value!!.account?.id)
        assertEquals("B is still signed in on the server", 3, server.requestCount)
    }

    @Test fun theAccountOfTheWaitingFilesSignsInWithoutAQuestion() = waiting { server, asker, connections, queue ->
        server.enqueue(loginReply("A"))
        assertTrue(connections.active.value!!.connection.login("member@example.org", "fixture") is LoginResult.Accepted)
        assertNull(asker.question.value)
        assertEquals(2, queue.size)
    }

    @Test fun aSignInScreenThatGoesAwayLeavesNoQuestionAndNoSession() = waiting { server, asker, connections, queue ->
        server.enqueue(loginReply("B"))
        server.enqueue(ok())
        val screen = launch { connections.active.value!!.connection.login("other@example.org", "fixture") }
        withTimeout(PATIENCE * 1000) { asker.question.first { it != null } }
        screen.cancelAndJoin()
        assertNull(asker.question.value)
        assertNull(connections.active.value!!.account)
        assertEquals(listOf("/api/v1/auth/login", "/api/v1/auth/logout"), List(2) { nextRequest(server).path })
        assertEquals(2, queue.size)
    }

    @Test fun aServerChangeEndsTheQuestionAndTheNewSession() = waiting { server, asker, connections, _ ->
        server.enqueue(loginReply("B"))
        server.enqueue(ok())
        val signIn = async { connections.active.value!!.connection.login("other@example.org", "fixture") }
        withTimeout(PATIENCE * 1000) { asker.question.first { it != null } }
        connections.select(Endpoint.parse(server.url("/other").toString(), true))
        assertNull(asker.question.value)
        assertEquals(LoginResult.Declined, withTimeout(PATIENCE * 1000) { signIn.await() })
        assertEquals("/api/v1/auth/login", nextRequest(server).path)
        val end = nextRequest(server)
        assertEquals("/api/v1/auth/logout", end.path)
        assertEquals("Bearer access-B", end.getHeader("Authorization"))
    }

    @Test fun anOldQuestionDoesNotRemoveANewerOne() = waiting { _, asker, connections, _ ->
        fun ask(id: String) = async(start = CoroutineStart.UNDISPATCHED) { asker.admits(connections.active.value!!.copy(account = session(id).user)) }
        val old = ask("B")
        val newer = ask("C")
        val question = asker.question.value!!
        old.cancelAndJoin()
        assertSame(question, asker.question.value)
        question.answer(true)
        assertTrue(newer.await())
        assertNull(asker.question.value)
    }

    @Test fun anEndedSessionIsKnownUntilTheNextSignIn() = runBlocking {
        MockWebServer().use { server ->
            val store = MemoryStore(SavedConnection(endpoint(server), "scope", session("A")))
            fun start() = Connections(store).let { it to UploadQueue(temporary.root, this) { it.active.value } }
            val (first, queue) = start()
            assertFalse(first.active.value!!.ended)
            repeat(2) { server.enqueue(MockResponse().setResponseCode(401)) }
            assertEquals(Failure.Expired, failure { first.active.value!!.connection.api("auth", "me") })
            queue.add(UploadTarget("scope-A", "home", "item-1"), listOf(photo(), photo()))
            assertTrue(first.active.value!!.ended)
            assertEquals(2, queue.waitingFor(first.active.value!!))

            // The app was closed and opened again.
            val (second, waiting) = start()
            assertTrue(second.active.value!!.ended)
            assertEquals(2, waiting.waitingFor(second.active.value!!))
            server.enqueue(loginReply("A"))
            second.active.value!!.connection.login("member@example.org", "fixture")
            assertFalse(second.active.value!!.ended)
            assertFalse(start().first.active.value!!.ended)

            // Signing out needs no explanation.
            server.enqueue(ok())
            second.signOut(second.active.value!!)
            assertNull(second.active.value!!.account)
            assertFalse(second.active.value!!.ended)
            assertEquals("the files of the account before", 0, waiting.waitingFor(second.active.value!!))
            assertFalse(start().first.active.value!!.ended)
        }
    }

    /** The app can be closed in the middle of a renewal. */
    @Test fun aSessionThatWasLostInARenewalHasEnded() = runBlocking {
        MockWebServer().use { server ->
            val store = MemoryStore(SavedConnection(endpoint(server), "scope", session("A")))
            val connections = Connections(store)
            var during: SavedConnection? = null
            server.dispatcher = object : Dispatcher() {
                override fun dispatch(request: RecordedRequest) = when (request.path) {
                    "/api/v1/auth/refresh" -> loginReply("A").also { during = store.read() }
                    else -> if (request.getHeader("Authorization") == "Bearer access-A" && during == null) MockResponse().setResponseCode(401) else ok()
                }
            }
            connections.active.value!!.connection.api("auth", "me")
            assertTrue(Connections(MemoryStore(during)).active.value!!.ended)
            assertFalse("the renewal went well", connections.active.value!!.ended)
            assertFalse(store.read()!!.ended)
        }
    }

    /** Answers a renewal with [status] once, and refuses the session until then or until somebody signs in. */
    private fun renewalFails(server: MockWebServer, status: Int, paths: MutableList<String>) {
        val valid = AtomicReference(false)
        val renewals = AtomicInteger()
        server.dispatcher = object : Dispatcher() {
            override fun dispatch(request: RecordedRequest): MockResponse {
                paths += request.path!!
                return when {
                    request.path == "/api/v1/auth/login" -> loginReply("A").also { valid.set(true) }
                    request.path == "/api/v1/auth/refresh" ->
                        if (renewals.incrementAndGet() == 1) MockResponse().setResponseCode(status) else loginReply("A").also { valid.set(true) }
                    request.path == "/api/v1/forgot-password" -> ok()
                    !valid.get() -> MockResponse().setResponseCode(401)
                    request.path!!.contains("/files?") -> ok("""{"data":[]}""")
                    request.path!!.endsWith("/uploads/file") -> ok(uploaded)
                    else -> ok()
                }
            }
        }
    }

    @Test fun filesGoOnByThemselvesAfterTheNextSignIn() {
        for (status in listOf(401, 403, 500, 502)) {
            val paths = CopyOnWriteArrayList<String>()
            waiting(session("A"), { renewalFails(it, status, paths) }) { _, _, connections, queue ->
                until { queue.of("scope-A").any { it.failure != null } }
                assertNull(connections.active.value!!.account)
                assertEquals(Failure.Expired.message(), queue.of("scope-A").firstNotNullOf { it.note() })
                queue.resume()
                connections.active.value!!.connection.login("member@example.org", "fixture")
                queue.resume()
                until { queue.size == 0 }
                assertEquals("$status", 1, paths.count { it == "/api/v1/auth/refresh" })
            }
        }
    }

    @Test fun filesGoOnByThemselvesAfterTheRateLimit() {
        val paths = CopyOnWriteArrayList<String>()
        waiting(session("A"), { renewalFails(it, 429, paths) }) { _, _, connections, queue ->
            until { queue.of("scope-A").any { it.failure != null } }
            // Another file that does not wait is on its way now, ahead of these two.
            repeat(2) { connections.active.value!!.connection.ask("forgot-password", obj()) }
            assertEquals("the other file waits, too", listOf("g/home/uploads/file", "auth/refresh", "forgot-password", "forgot-password"),
                paths.map { it.removePrefix("/api/v1/") })
            assertEquals("A", connections.active.value!!.account?.id)
            assertEquals("all files say the same", List(2) { R.string.upload_again }, queue.of("scope-A").map { it.note() })
            queue.resume()
            until { queue.size == 0 }
        }
    }

    @Test fun aServerErrorIsTriedAgainAFewTimes() {
        for (status in listOf(500, 502, 503, 504)) queues { server, target, open ->
            val sent = AtomicInteger()
            server.dispatcher = object : Dispatcher() {
                override fun dispatch(request: RecordedRequest) = if (request.path!!.contains("/files?")) ok("""{"data":[]}""")
                    else MockResponse().setResponseCode(status).also { sent.incrementAndGet() }
            }
            val queue = open()
            queue.add(target, listOf(photo()))
            val upload = queue.of(target.account).single()
            until { !upload.queued }
            for ((tries, pause) in listOf(30, 120, 480).withIndex()) {
                assertEquals(tries + 1, sent.get())
                assertEquals(R.string.upload_again, upload.note())
                clock += pause * 1000 - 1
                queue.resume()
                assertFalse("the pause of $pause seconds is not over", upload.queued)
                clock += 1
                queue.resume()
                assertTrue(upload.queued)
                until { !upload.queued }
            }
            assertEquals(4, sent.get())
            assertEquals("now it is up to the user", Failure.Server.message(), upload.note())
            clock += 86_400_000
            queue.resume()
            assertFalse(upload.queued)

            queue.retry(listOf(upload))
            until { !upload.queued }
            assertEquals(5, sent.get())
            assertEquals(R.string.upload_again, upload.note())
            queue.discard(listOf(upload))
        }
    }

    @Test fun aNewSignInStartsTheTriesAnew() {
        // After the first error, during the longest pause, and after the last try.
        for (tries in listOf(1, 3, 4)) {
            val phase = AtomicReference("fails")
            val prepare = { server: MockWebServer ->
                server.dispatcher = object : Dispatcher() {
                    override fun dispatch(request: RecordedRequest) = when {
                        phase.get() == "ended" -> MockResponse().setResponseCode(401)
                        request.path == "/api/v1/auth/login" || request.path == "/api/v1/auth/refresh" -> loginReply("A")
                        // The session is renewed for this call.
                        request.path == "/api/v1/auth/me" && request.getHeader("Authorization") == "Bearer old" -> MockResponse().setResponseCode(401)
                        request.path!!.contains("/files?") -> ok("""{"data":[]}""")
                        request.path!!.endsWith("/uploads/file") -> if (phase.get() == "fails") MockResponse().setResponseCode(503) else ok(uploaded)
                        else -> ok()
                    }
                }
            }
            val first = session("A").run { Session(user, "old", refresh, csrf, expiresAt) }
            waiting(first, prepare) { _, _, connections, queue ->
                val connection = connections.active.value!!.connection
                val files = queue.of("scope-A")
                for (pause in listOf(30_000L, 120_000L, 480_000L).take(tries - 1)) {
                    until { files.none { it.queued } }
                    clock += pause
                    queue.resume()
                }
                until { files.none { it.queued } }
                connection.api("auth", "me")
                queue.resume()
                assertEquals("a renewed session changes nothing", emptyList<Upload>(), files.filter { it.queued })

                phase.set("ended")
                assertEquals(Failure.Expired, failure { connection.api("auth", "me") })
                phase.set("fails")
                connection.login("member@example.org", "fixture")
                queue.resume()
                assertEquals("$tries", 2, files.count { it.queued })
                until { files.none { it.queued } }
                clock += 30_000
                queue.resume()
                assertEquals("the pauses start with the shortest one", 2, files.count { it.queued })
                phase.set("works")
                until { files.none { it.queued } }
                clock += 120_000
                queue.resume()
                until { queue.size == 0 }
            }
        }
    }

    @Test fun aFileThatArrivedDespiteAServerErrorIsNotSentAgain() = queues { server, target, open ->
        server.enqueue(MockResponse().setResponseCode(504))
        val queue = open()
        queue.add(target, listOf(photo()))
        until { queue.of(target.account).single().failure != null }
        server.takeRequest()
        server.enqueue(ok("""{"data":[{"id":"arrived","attributes":{"sha256":"$picture","created_at":"${java.time.Instant.now()}"}}]}"""))
        server.enqueue(ok())
        clock += 30_000
        queue.resume()
        until { queue.finished == 1 }
        assertTrue(server.takeRequest().path!!.contains("/files?"))
        assertTrue(server.takeRequest().path!!.endsWith("/files/arrived/links"))
    }

    /** Nothing tells whether a backup has arrived, and each try sends all of it. */
    @Test fun aBackupIsNotTriedAgainByItself() = queues { server, target, open ->
        server.enqueue(MockResponse().setResponseCode(502))
        val queue = open()
        queue.add(target.copy(item = "", backup = true), listOf(photo()))
        val upload = queue.of(target.account).single()
        until { !upload.queued }
        clock += 86_400_000
        queue.resume()
        assertFalse(upload.queued)
        assertEquals(Failure.Server.message(), upload.note())
    }

    @Test fun filesOfAnotherAccountAreRemoved() = queues { server, target, open ->
        repeat(2) { server.enqueue(MockResponse().setResponseCode(500)) }
        val queue = open()
        queue.add(target.copy(account = "other"), listOf(photo()))
        queue.add(target, listOf(photo()))
        until { queue.of(target.account, "home").single().failure != null }
        assertEquals("another account sends nothing", 1, server.requestCount)
        queue.keepOnly { it == target.account }
        assertEquals(1, queue.size)
        assertEquals(2, temporary.root.listFiles()!!.size)
    }
}
