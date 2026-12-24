import Foundation
import Testing

@testable import InventarioCore

@Suite(.timeLimit(.minutes(5)))
struct DownloadTests {
    @Test
    func aDownloadReplacesTheFileAndLeavesNothingElse() async throws {
        let server = try await StubServer { _ in .whole(200, Data(repeating: 7, count: 3_000_000)) }
        let folder = try Folder()
        try Data("old".utf8).write(to: folder.file("photo"))

        let target = Target(file: folder.file("photo"))
        _ = try await Transport.sample(server).download(try Call.sample(server), to: target)

        #expect(try Data(contentsOf: folder.file("photo")) == Data(repeating: 7, count: 3_000_000))
        #expect(try folder.names == ["photo"])
    }

    @Test
    func aRefusedDownloadKeepsTheFileAndGivesTheReason() async throws {
        let server = try await StubServer { _ in .status(404, #"{"errors": []}"#) }
        let folder = try Folder()
        try Data("old".utf8).write(to: folder.file("photo"))

        let target = Target(file: folder.file("photo"))
        let answer = try await Transport.sample(server).download(try Call.sample(server), to: target)

        #expect(answer.response.statusCode == 404)
        #expect(answer.body == Data(#"{"errors": []}"#.utf8))
        #expect(try folder.text("photo") == "old")
        #expect(try folder.names == ["photo"])
    }

    @Test
    func aDownloadThatBreaksOffLeavesNoFile() async throws {
        let (start, rest) = (Latch(), Latch())
        let server = try await StubServer { _ in
            await start.wait()
            var reply = Reply.slow("half", then: "rest", after: rest, type: "application/octet-stream")
            reply.parts[2] = .end
            return reply
        }
        let folder = try Folder()
        let clock = TestClock()
        let transport = try Transport.sample(server, clock: clock)
        let loading = Task { [call = try Call.sample(server)] in
            try await transport.download(call, to: Target(file: folder.file("photo")))
        }
        try await clock.hasSleeper(for: .seconds(10))
        start.open()
        // The short wait ends when the content begins to arrive.
        try await clock.hasNoSleeper(for: .seconds(10))
        #expect(try folder.names.map { $0.hasSuffix(".part") } == [true])

        rest.open()

        await #expect(throws: Unanswered.failed(.network, left: true)) { try await loading.limitedValue }
        #expect(try folder.names.isEmpty)
    }

    @Test
    func aDownloadOverTheLimitIsRefusedByItsLength() async throws {
        let never = Latch()
        defer { never.open() }
        let server = try await StubServer { _ in
            .slow("a", then: "bcd", after: never, type: "application/octet-stream")
        }
        let folder = try Folder()

        await #expect(throws: Unanswered.failed(.tooLarge, left: true)) {
            try await Transport.sample(server).download(
                try Call.sample(server), to: Target(file: folder.file("photo"), limit: 3)
            )
        }
        #expect(try folder.names.isEmpty)
    }

    /// Such an answer ends with its connection, so nobody knows its length before.
    @Test
    func aDownloadWithoutALengthEndsAtTheLimit() async throws {
        let server = try await StubServer { _ in
            Reply(parts: [.bytes(Data("HTTP/1.1 200 OK\r\nContent-Type: image/png\r\n\r\nabcd".utf8)), .end])
        }
        let folder = try Folder()
        let transport = try Transport.sample(server)

        await #expect(throws: Unanswered.failed(.tooLarge, left: true)) {
            try await transport.download(try Call.sample(server), to: Target(file: folder.file("photo"), limit: 3))
        }
        #expect(try folder.names.isEmpty)
        _ = try await transport.download(try Call.sample(server), to: Target(file: folder.file("photo"), limit: 4))
        #expect(try folder.text("photo") == "abcd")
    }

    @Test
    func aDownloadThatCannotBeWrittenIsAProblemOfTheStorage() async throws {
        let server = try await StubServer { _ in .json("content") }
        let folder = try Folder()

        let target = Target(file: folder.file("no/such/photo"))

        await #expect(throws: Unanswered.failed(.storage, left: true)) {
            try await Transport.sample(server).download(try Call.sample(server), to: target)
        }
    }

    @Test
    func onlyTheStartOfALongRefusalIsRead() async throws {
        let server = try await StubServer { _ in .whole(500, Data(repeating: 65, count: 5_000_000)) }

        #expect(try await Transport.sample(server).send(try Call.sample(server, .post)).body.count == 16 << 10)
    }
}
