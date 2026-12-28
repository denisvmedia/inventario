import Foundation
import Testing

@testable import InventarioCore

@Suite(.timeLimit(.minutes(5)))
struct UploadPauseTests {
    @Test
    func stoppingTheBatchCancelsTheCurrentRequestAndKeepsEveryCopyUntilRetry() async throws {
        let bench = try await UploadBench()
        let started = Watched(0)
        let send: UploadQueue.Sender = { _, _, _ in
            started.change { $0 += 1 }
            try await Task.sleep(for: .seconds(60))
        }
        let queue = UploadQueue(bench.connections, folders: bench.folder.accounts, clock: bench.clock, send: send)
        _ = await queue.add([try bench.photo(), try bench.photo()], to: .item)
        try await started.first { $0 == 1 }
        let ids = Set(await queue.uploads.map(\.id))
        #expect(ids.count == 2)
        await queue.pause(ids)
        await queue.settled()
        await queue.resumeAll()
        #expect(started.value == 1)
        let state = await queue.updates().first { _ in true }
        let stopped = try #require(state)
        #expect(stopped.continuing.isEmpty)
        #expect(Set(stopped.uploads.map(\.id)) == ids)
        #expect(stopped.uploads.allSatisfy { $0.paused })
        #expect(stopped.uploads.allSatisfy { $0.needsAttention })
        #expect(await queue.records.count == 2)

        // System expiration is not a permanent refusal. The next launch reads the existing copies.
        let next = bench.open()
        bench.answer(.uploaded("a"), .json("{}"), .uploaded("b"), .json("{}"))
        await next.resumeAll()
        #expect(await next.uploads.isEmpty)
        #expect(try bench.stored.isEmpty)
        #expect(bench.paths() == ["uploads/file", "a/links", "uploads/file", "b/links"])
    }

    @Test
    func retryContinuesAfterAnInterruptedAnswerWithoutSendingAnotherCopy() async throws {
        let bench = try await UploadBench(.files(Reply.row("arrived")), .json("{}"))
        let started = Watched(false)
        let send: UploadQueue.Sender = { connection, attempt, session in
            if started.value { return try await connection.bring(attempt, as: session) }
            var record = attempt.record
            record.tried = Date()
            try await attempt.save(record)
            started.change { $0 = true }
            try await Task.sleep(for: .seconds(60))
        }
        let queue = UploadQueue(bench.connections, folders: bench.folder.accounts, clock: bench.clock, send: send)
        _ = await queue.add([try bench.photo()], to: .item)
        try await started.first { $0 }
        let id = try #require(await queue.uploads.first?.id)
        await queue.pause([id])
        await queue.settled()
        await queue.retryAll()
        #expect(bench.paths() == ["files", "arrived/links"])
        #expect(await queue.uploads.isEmpty)
    }

    @Test
    func aLateStopLeavesARefusalAlone() async throws {
        let bench = try await UploadBench(.status(413))
        let queue = bench.open()
        _ = await queue.send(try bench.photo())
        await queue.pause(Set(await queue.uploads.map(\.id)))
        #expect(await queue.failures == [.tooLarge])
        #expect(await queue.uploads.first?.paused == false)
    }
}
