import Foundation
import Testing

@testable import InventarioCore

@Suite(.timeLimit(.minutes(5)))
struct TrashTests {
    private let home = Inventory.sample("home")

    @Test
    func thePageReadsTheDeadlineAndFallsBackToThePath() async throws {
        let server = try await StubServer { _ in
            .json("""
                {"data":[{"id":"f","attributes":{"title":" ","path":"folder/photo.jpg","mime_type":"image/jpeg"},
                  "meta":{"expires_at":"2027-01-21T12:00:00Z"}}],"meta":{"total_pages":3,"total":105}}
                """)
        }
        let page = try await Connection.sample(server).trash(.files, in: home, page: 2)
        #expect(server.targets == ["GET /api/v1/g/home/trash/files?page=2&per_page=50"])
        #expect(page.hasMore && page.total == 105)
        let entry = try #require(page.entries.first)
        #expect(entry.name == "folder/photo.jpg")
        #expect(entry.isPhoto)
        #expect(entry.until != nil)
    }

    @Test(arguments: [TrashKind.items, .files], [true, false])
    func batchesHaveAtMostOneHundredIDs(kind: TrashKind, purge: Bool) async throws {
        let server = try await StubServer { request in
            let body = try? JSONValue(json: request.body)
            let ids = body?["data"]["attributes"]["ids"].texts ?? []
            let changed = ids.dropLast().map { "\"\($0)\"" }.joined(separator: ",")
            return .json("""
                {"data":{"attributes":{"succeeded":[\(changed)],
                "failed":[{"id":"\(ids.last ?? "")","code":"not_found"}]}}}
                """)
        }
        let connection = try Connection.sample(server)
        let ids = (1...201).map(String.init)
        let result = try await connection.changeTrash(kind, in: home, ids: ids, purge: purge)
        let path = "POST /api/v1/g/home/trash/\(kind.rawValue)/\(purge ? "purge" : "restore")"
        #expect(server.targets == Array(repeating: path, count: 3))
        #expect(result.changed.count == 198)
        #expect(result.failed.map(\.id) == ["100", "200", "201"])
        #expect(result.failed.first?.code == "not_found")
        for request in server.requests {
            #expect(try JSONValue(json: request.body)["data"]["type"].text == kind.rawValue)
        }
    }

    @Test(arguments: Role.allCases)
    func onlyManagersCanDeleteAndEveryoneWhoWritesCanRestore(role: Role) async throws {
        let server = try await StubServer { _ in .json(#"{"data":{"attributes":{"succeeded":["x"]}}}"#) }
        let connection = try Connection.sample(server)
        let inventory = Inventory.sample("home", role: role)
        let restored = try? await connection.changeTrash(.items, in: inventory, ids: ["x"], purge: false)
        let purged = try? await connection.changeTrash(.files, in: inventory, ids: ["x"], purge: true)
        let emptied: Void? = try? await connection.emptyTrash(in: inventory)
        #expect((restored != nil) == (role != .viewer))
        #expect((purged != nil) == (role == .admin || role == .owner))
        #expect((emptied != nil) == (role == .admin || role == .owner))
        if role == .viewer { #expect(server.requests.isEmpty) }
    }
}
