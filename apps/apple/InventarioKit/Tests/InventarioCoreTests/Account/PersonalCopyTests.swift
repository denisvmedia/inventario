import Foundation
import Testing

@testable import InventarioCore

@Suite(.timeLimit(.minutes(5)))
struct PersonalCopyTests {
    private static let link = "/api/v1/data-exports/1?uid=user&exp=1&sig=s"
    private let copy = PersonalCopy(
        id: "1", state: .done, requested: Date(timeIntervalSince1970: 1_798_156_800), items: 3, bytes: 7
    )

    @Test
    func theListTellsWhenAnotherCopyIsPossible() async throws {
        let server = try await StubServer { _ in
            .json("""
                {"next_request_at": "2026-12-26T00:00:00Z", "retention_days": 7, "exports": [
                  {"id": "1", "status": "completed", "created_at": "2026-12-25T00:00:00Z", "item_count": 3,
                   "size_bytes": 2048},
                  {"id": "2", "status": "in_progress"}, {"id": "3", "status": "later"}
                ]}
                """)
        }

        let list = try await Connection.sample(server).personalCopies()

        #expect(list.copies.map(\.state) == [.done, .running, .failed])
        #expect(list.copies[0].fileName == "inventario-2026-12-25.tar.gz")
        #expect(list.copies[0].bytes == 2_048)
        #expect(list.isBeingPrepared)
        #expect(!list.allowsRequest(at: .distantFuture))
    }

    @Test
    func aRequestWaitsForTheTimeOfTheServer() {
        let time = Date(timeIntervalSince1970: 1_000)
        let list = PersonalCopyList(copies: [copy], nextRequest: time)

        #expect(!list.allowsRequest(at: time - 1))
        #expect(list.allowsRequest(at: time))
        #expect(PersonalCopyList(copies: [], nextRequest: nil).allowsRequest(at: time))
    }

    @Test
    func theArchiveComesFromASignedLink() async throws {
        let server = try await StubServer { request in
            request.target.hasSuffix("download-url") ? .json(#"{"url": "\#(Self.link)"}"#) : .json("archive")
        }
        let folder = try Folder()
        let file = folder.file(copy.fileName)

        try await Connection.sample(server).download(copy, to: file)

        #expect(server.targets == ["POST /api/v1/users/me/data-exports/1/download-url", "GET \(Self.link)"])
        #expect(try server.sent(1)["Authorization"] == nil)
        #expect(try server.sent(1)["Cookie"] == "refresh_token=refresh-A")
        #expect(try folder.text(copy.fileName) == "archive")
    }

    /// Behind some proxies an answer does not say its length, and then the system takes any end for the right one.
    @Test(arguments: ["Content-Length: 10\r\n", ""])
    func aDownloadThatIsCutOffLeavesNoFile(length: String) async throws {
        let server = try await StubServer { request in
            request.target.hasSuffix("download-url") ? .json(#"{"url": "\#(Self.link)"}"#)
                : Reply(parts: [.bytes(Data("HTTP/1.1 200 OK\r\n\(length)\r\narch".utf8)), .end])
        }
        let folder = try Folder()

        await #expect(throws: Failure.network) {
            try await Connection.sample(server).download(copy, to: folder.file(copy.fileName))
        }
        #expect(try folder.names == [])
    }
}
