import Foundation
import Testing

@testable import InventarioCore

/// What the queue does by itself after a failure.
@Suite(.timeLimit(.minutes(5)))
struct UploadRetryTests {
    @Test(arguments: [500, 502, 503, 504])
    func aServerErrorIsTriedAgainAFewTimes(status: Int) async throws {
        let bench = try await UploadBench(.status(status))
        let queue = bench.open()
        _ = await queue.send(try bench.photo())
        #expect(await queue.uploads.map(\.triesAgain) == [true])

        for (number, pause) in [30, 120, 480].enumerated() {
            let before = bench.server.requests.count
            bench.clock.advance(by: .seconds(pause - 1))
            await queue.resumeAll()
            #expect(bench.server.requests.count == before, "It has not waited for \(pause) seconds")

            bench.answer(.files(), .status(status))
            bench.clock.advance(by: .seconds(1))
            await queue.resumeAll()
            #expect(bench.paths(from: before) == ["files", "uploads/file"])
            #expect(await queue.failures == [.server])
            #expect(await queue.uploads.map(\.triesAgain) == [number < 2])
        }
        let before = bench.server.requests.count
        bench.clock.advance(by: .seconds(3600))
        await queue.resumeAll()
        #expect(bench.server.requests.count == before)

        // The person asks for a try, and the pauses begin anew.
        bench.answer(.files(), .status(status))
        await queue.retryAll()
        #expect(await queue.uploads.map(\.triesAgain) == [true])
    }

    @Test
    func anotherAnswerIsNotTriedAgain() async throws {
        let bench = try await UploadBench(.status(501))
        let queue = bench.open()
        _ = await queue.send(try bench.photo())
        #expect(await queue.uploads.map(\.triesAgain) == [false])

        bench.clock.advance(by: .seconds(3600))
        await queue.resumeAll()

        #expect(bench.server.requests.count == 1)
    }

    @Test
    func aFileThatArrivedDespiteAServerErrorIsNotSentAgain() async throws {
        let bench = try await UploadBench(.status(504))
        let queue = bench.open()
        _ = await queue.send(try bench.photo())

        bench.answer(.files(Reply.row("arrived")), .json("{}"))
        bench.clock.advance(by: .seconds(30))
        await queue.resumeAll()

        #expect(bench.paths(from: 1) == ["files", "arrived/links"])
        #expect(await queue.uploads.isEmpty)
    }

    @Test
    func aNewSignInStartsTheTriesAnew() async throws {
        let bench = try await UploadBench(.status(503))
        let queue = bench.open()
        _ = await queue.send(try bench.photo())
        for pause in [30, 120, 480] {
            bench.answer(.files(), .status(503))
            bench.clock.advance(by: .seconds(pause))
            await queue.resumeAll()
        }
        #expect(await queue.uploads.map(\.triesAgain) == [false])

        bench.answer(.signedIn("B"))
        _ = try await bench.connections.connection.login(email: "person@example.org", password: Secret("password"))
        let before = bench.server.requests.count
        bench.answer(.files(), .status(503))
        await queue.resumeAll()

        #expect(bench.paths(from: before) == ["files", "uploads/file"], "It has not tried at once")
        #expect(await queue.uploads.map(\.triesAgain) == [true])
    }

    /// Issue #3501 brings the import. Its rule is here already: nothing tells whether a backup has arrived.
    @Test
    func aBackupIsNotTriedAgainByItself() async throws {
        let bench = try await UploadBench()
        let tries = Watched(0)
        let queue = UploadQueue(
            bench.connections, folders: bench.folder.accounts, clock: bench.clock,
            send: { _, _, _ in
                tries.change { $0 += 1 }
                throw UploadProblem(failure: .server, status: 503)
            }
        )
        let backup = UploadTarget(owner: UploadBench.owner, inventory: "home", isBackup: true)
        _ = await queue.send(try bench.photo(), to: backup)
        #expect(await queue.uploads.map(\.triesAgain) == [false])

        bench.clock.advance(by: .seconds(3600))
        await queue.resumeAll()

        #expect(tries.value == 1)
        #expect(await queue.failures == [.server])
    }

    /// The limit is for the whole account, so a second file would only be refused, too.
    @Test
    func theRateLimitStopsAllFilesUntilTheNextLook() async throws {
        let bench = try await UploadBench(.status(413), .status(413))
        _ = await bench.open().send(try bench.photo("1"), try bench.photo("2"))
        // Both files wait when the app starts.
        let queue = bench.open()
        bench.answer(.files(), .status(429))
        await queue.resumeAll()
        #expect(await queue.failures == [.rateLimited, .rateLimited])
        #expect(bench.paths(from: 2) == ["files", "uploads/file"])

        bench.answer(.files(), .uploaded("1"), .json("{}"), .files(), .uploaded("2"), .json("{}"))
        await queue.resumeAll()

        #expect(await queue.uploads.isEmpty)
    }

    /// The queue looks for work every 30 seconds as long as its task runs, and after a change of the session.
    @Test
    func itGoesOnByItself() async throws {
        let bench = try await UploadBench(.hangUp)
        let queue = bench.open()
        let work = Task { await queue.run() }
        defer { work.cancel() }
        try await bench.clock.hasSleeper(for: UploadQueue.interval)
        _ = await queue.send(try bench.photo())
        #expect(await queue.failures == [.network])

        bench.answer(.files(), .uploaded(), .json("{}"))
        bench.clock.advance(by: UploadQueue.interval)

        try await bench.server.request(3)
        await queue.settled()
        #expect(await queue.uploads.isEmpty)
        #expect(bench.paths(from: 1) == ["files", "uploads/file", "file-1/links"])
    }

    /// The reason stays in sight while the queue tries again by itself. It would go and come every 30 seconds.
    @Test
    func theFailureStaysDuringATryThatNobodyHasAskedFor() async throws {
        let bench = try await UploadBench(.hangUp)
        let queue = bench.open()
        _ = await queue.send(try bench.photo())

        bench.answer(.silence)
        await queue.resume()
        try await bench.server.request(1)
        #expect(await queue.failures == [.network])

        await queue.retry(Set(await queue.uploads.map(\.id)))
        #expect(await queue.failures == [nil])
    }
}
