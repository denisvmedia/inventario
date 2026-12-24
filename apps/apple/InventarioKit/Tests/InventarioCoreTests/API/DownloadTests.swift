import Foundation
import Testing

@testable import InventarioCore

@Suite(.timeLimit(.minutes(1)))
struct DownloadTests {
    @Test
    func aDownloadReplacesTheFileAndLeavesNothingElse() async throws {
        let server = try await StubServer { _ in .whole(200, Data(repeating: 7, count: 3_000_000)) }
        let folder = try Folder()
        try Data("old".utf8).write(to: folder.file("photo"))

        _ = try await Transport.sample(server).download(try Call.sample(server), to: folder.file("photo"))

        #expect(try Data(contentsOf: folder.file("photo")) == Data(repeating: 7, count: 3_000_000))
        #expect(try folder.names == ["photo"])
    }

    @Test
    func aRefusedDownloadKeepsTheFileAndGivesTheReason() async throws {
        let server = try await StubServer { _ in .status(404, #"{"errors": []}"#) }
        let folder = try Folder()
        try Data("old".utf8).write(to: folder.file("photo"))

        let answer = try await Transport.sample(server).download(try Call.sample(server), to: folder.file("photo"))

        #expect(answer.response.statusCode == 404)
        #expect(answer.body == Data(#"{"errors": []}"#.utf8))
        #expect(try folder.text("photo") == "old")
        #expect(try folder.names == ["photo"])
    }

    @Test
    func aDownloadThatBreaksOffLeavesNoFile() async throws {
        let server = try await StubServer { _ in
            Reply(parts: [.bytes(Data("HTTP/1.1 200 OK\r\nContent-Length: 100\r\n\r\nhalf".utf8)), .end])
        }
        let folder = try Folder()

        await #expect(throws: Unanswered.failed(.network, left: true)) {
            try await Transport.sample(server).download(try Call.sample(server), to: folder.file("photo"))
        }
        #expect(try folder.names.isEmpty)
    }

    @Test
    func aDownloadThatCannotBeWrittenIsAProblemOfTheStorage() async throws {
        let server = try await StubServer { _ in .json("content") }
        let folder = try Folder()

        await #expect(throws: Unanswered.failed(.storage, left: true)) {
            try await Transport.sample(server).download(try Call.sample(server), to: folder.file("no/such/photo"))
        }
    }

    @Test
    func onlyTheStartOfALongRefusalIsRead() async throws {
        let server = try await StubServer { _ in .whole(500, Data(repeating: 65, count: 5_000_000)) }

        #expect(try await Transport.sample(server).send(try Call.sample(server, .post)).body.count == 16 << 10)
    }
}
