import Foundation
import Testing

@testable import InventarioCore

/// The files that the server has already.
@Suite(.timeLimit(.minutes(5)))
struct AttachmentCallsTests {
    private let home = Inventory.sample("home")

    private func query(_ server: StubServer) throws -> [String: String] {
        let target = try #require(server.requests.last).target
        #expect(target.hasPrefix("/api/v1/g/home/files?"))
        let items = URLComponents(string: target)?.queryItems ?? []
        return Dictionary(items.map { ($0.name, $0.value ?? "") }) { _, last in last }
    }

    @Test
    func aPageOfFilesIsAskedFor() async throws {
        let limit = PageSize.scrolled
        let server = try await StubServer { _ in .files(Reply.row("1"), Reply.row("2"), total: limit * 2) }
        let connection = try Connection.sample(server)

        let first = try await connection.attachableFiles(in: home, search: "  ", page: 1)
        #expect(try query(server) == ["picker": "true", "page": "1", "limit": String(limit)])
        #expect(first.entries.map(\.id) == ["1", "2"])
        #expect(first.hasMore)

        let last = try await connection.attachableFiles(in: home, search: " red & blue ", page: 2)
        #expect(
            try query(server) == ["picker": "true", "page": "2", "limit": String(limit), "search": "red & blue"]
        )
        #expect(!last.hasMore)
        #expect(last.total == limit * 2)
    }

    /// An item keeps its documents apart. A place has one set of files next to its pictures.
    @Test(arguments: [
        (UploadTarget.Kind.commodity, "image/jpeg", "images"), (.commodity, "application/pdf", "documents"),
        (.draft, "image/jpeg", "images"), (.draft, "application/pdf", "documents"),
        (.area, "image/png", "images"), (.area, "application/pdf", "files"), (.location, "text/plain", "files")
    ])
    func aFileIsAttachedToItsGroup(kind: UploadTarget.Kind, type: String, group: String) async throws {
        let server = try await StubServer { _ in .json("{}") }
        let file = try Attachment(["id": "f1", "attributes": ["mime_type": .text(type)]])

        try await Connection.sample(server).attach(file, to: .to("thing", kind))

        let request = try server.sent(0)
        #expect(request.method == "POST")
        #expect(request.target == "/api/v1/g/home/files/f1/links")
        let link = try JSONValue(json: request.body)["data"]["attributes"]
        #expect(link["entity_type"] == .text(kind.rawValue))
        #expect(link["entity_id"] == "thing")
        #expect(link["meta"] == .text(group))
    }
}
