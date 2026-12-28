import Foundation
import Testing

@testable import InventarioCore

/// The list of all files, and what changes them there.
@Suite(.timeLimit(.minutes(5)))
struct FileListCallsTests {
    private let home = Inventory.sample("home")

    private func parameters(of target: String) -> [String: String] {
        let items = URLComponents(string: target)?.queryItems ?? []
        return Dictionary(items.map { ($0.name, $0.value ?? "") }) { _, last in last }
    }

    // MARK: - The list

    /// The question with everything in it. The tags are in one order, whatever the order of the choice was.
    @Test(arguments: [
        (FileQuery(), [:]),
        (FileQuery { $0.search = "  " }, [:]),
        (FileQuery { $0.search = " red & blue " }, ["search": "red & blue"]),
        (FileQuery { $0.kind = .documents }, ["category": "documents"]),
        (FileQuery { $0.tags = ["warranty", "bike", "old"] }, ["tags": "bike,old,warranty"]),
        (
            FileQuery { ($0.search, $0.kind, $0.tags) = ("a", .images, ["b"]) },
            ["search": "a", "category": "images", "tags": "b"]
        )
    ])
    func aQueryBecomesParameters(query: FileQuery, expected: [String: String]) async throws {
        let server = try await StubServer { _ in .files(Reply.row("1"), Reply.row("2"), total: 61) }

        let page = try await Connection.sample(server).files(in: home, query, page: 2)

        let target = try server.sent(0).target
        #expect(target.hasPrefix("/api/v1/g/home/files?"))
        #expect(parameters(of: target) == expected.merging(["page": "2", "limit": "30"]) { $1 })
        #expect(page.entries.map(\.id) == ["1", "2"])
        #expect(page.total == 61)
        #expect(page.hasMore)
        #expect(try await !Connection.sample(server).files(in: home, query, page: 3).hasMore)
    }

    @Test
    func theNumberOfFiltersLeavesTheSearchOut() {
        #expect(FileQuery { $0.search = "a" }.filterCount == 0)
        let query = FileQuery { ($0.search, $0.kind, $0.tags) = ("a", .other, ["b", "c"]) }
        #expect(query.filterCount == 2)
        #expect(query.withoutFilters == FileQuery { $0.search = "a" })
    }

    @Test
    func theTagsAreThoseOfFiles() async throws {
        let server = try await StubServer { _ in
            .json(#"{"data": [{"id": "1", "slug": "receipt", "label": "Receipt"}], "meta": {"total": 1}}"#)
        }
        let tags = try await Connection.sample(server).fileTags(of: home)
        #expect(tags.map(\.label) == ["Receipt"])
        #expect(parameters(of: try server.sent(0).target)["kind"] == "file")
    }

    // MARK: - One file

    @Test
    func theDetailsOfAFileAreRead() async throws {
        let server = try await StubServer { _ in
            .json("""
                {"id": "f1", "type": "files", "attributes": {"title": "", "path": "scan-01", "description": "Page 1",
                 "tags": ["receipt"], "category": "documents"}}
                """)
        }
        let details = try await Connection.sample(server).details(of: "f1", in: home)
        #expect(try server.sent(0).target == "/api/v1/g/home/files/f1")
        #expect(
            details == FileDetails(title: "scan-01", description: "Page 1", tags: ["receipt"], kind: .documents)
        )
    }

    /// A server up to version 0.10.0 keeps the kind and takes the rest.
    @Test(arguments: [("other", true), ("documents", false), ("", true)])
    func theAnswerTellsWhetherTheKindWasTaken(answer: String, isTaken: Bool) async throws {
        let server = try await StubServer { _ in
            .json(#"{"data": {"id": "f1", "attributes": {"title": "New", "category": "\#(answer)"}}}"#)
        }
        let details = FileDetails(title: " New ", description: " Text ", tags: ["a", "New tag"], kind: .other)

        #expect(try await Connection.sample(server).save(details, of: "f1", in: home) == isTaken)

        let request = try server.sent(0)
        #expect(request.method == "PUT")
        #expect(request.target == "/api/v1/g/home/files/f1")
        let data = try JSONValue(json: request.body)["data"]
        #expect(data["id"] == "f1")
        #expect(
            data["attributes"]
                == ["title": "New", "description": "Text", "tags": ["a", "New tag"], "category": "other"]
        )
    }

    @Test
    func aTextIsAsLongAsTheServerTakesIt() {
        var details = FileDetails(title: "a")
        details.title = String(repeating: "ž", count: 300)
        details.description = String(repeating: "ж", count: 1100)
        #expect(details.title.count == 255)
        #expect(details.description.count == 1000)
        details.title = "  "
        #expect(!details.isComplete)
    }

    @Test
    func aFileThatIsGoneIsInTrash() async throws {
        let server = try await StubServer { _ in .status(404) }
        try await Connection.sample(server).moveToTrash(file: "f1", in: home)
        #expect(try server.sent(0).method == "DELETE")
        #expect(try server.sent(0).target == "/api/v1/g/home/files/f1")
    }

    @Test
    func aReviewHasTheKeyOfTheDevice() async throws {
        let server = try await StubServer { _ in .status(201, #"{"data": {"id": "s1", "attributes": {}}}"#) }

        #expect(try await Connection.sample(server).startReview(of: "f1", key: "key", in: home) == "s1")

        let request = try server.sent(0)
        #expect(request.target == "/api/v1/g/home/intake/sessions")
        let attributes = try JSONValue(json: request.body)["data"]["attributes"]
        #expect(attributes == ["client_key": "key", "sources": [["file_ids": ["f1"]]]])
    }

    @Test(arguments: [
        (503, "commodity_scan.provider_disabled", Failure.scanUnavailable), (409, "intake.queue_full", .rateLimited),
        (503, "", .server)
    ])
    func aRefusedReviewSaysWhy(status: Int, code: String, failure: Failure) async throws {
        let server = try await StubServer { _ in .status(status, #"{"errors": [{"code": "\#(code)"}]}"#) }
        let connection = try Connection.sample(server)
        await #expect(throws: failure) { try await connection.startReview(of: "f1", key: "key", in: home) }
    }

    @Test(arguments: [("image/jpeg", true), ("application/pdf", true), ("image/heic", false), ("text/plain", false)])
    func onlySomeFilesCanBeScanned(type: String, canBeScanned: Bool) throws {
        #expect(try Attachment(["id": "f1", "attributes": ["mime_type": .text(type)]]).canBeScanned == canBeScanned)
    }

    // MARK: - Several files

    private func ids(_ range: Range<Int>) -> [String] { range.map { "f\($0)" } }

    private static func ids(in request: StubServer.Request) -> [String] {
        (try? JSONValue(json: request.body))?["data"]["attributes"]["ids"].texts ?? []
    }

    /// Refuses the file f150, and leaves f7 as it was.
    private static func answer(_ request: StubServer.Request) -> Reply {
        let ids = Self.ids(in: request)
        let others = ids.filter { !["f7", "f150"].contains($0) }.map { "\"\($0)\"" }.joined(separator: ",")
        let skipped = ids.contains("f7") ? #"{"id": "f7", "reason": "unchanged"}"# : ""
        let failed = ids.contains("f150") ? #"{"id": "f150", "error": "gone", "code": "not_found"}"# : ""
        return .json("""
            {"data": {"attributes": {"succeeded": [\(others)], "skipped": [\(skipped)], "failed": [\(failed)]}}}
            """)
    }

    @Test
    func manyFilesGoInParts() async throws {
        let server = try await StubServer { Self.answer($0) }

        let result = try await Connection.sample(server).changeTags(
            ofFiles: ids(0..<250), added: ["New tag"], removed: ["old"], in: home
        )

        let requests = server.requests
        #expect(requests.map(\.target) == Array(repeating: "/api/v1/g/home/files/bulk-update", count: 3))
        let bodies = try requests.map { try JSONValue(json: $0.body)["data"]["attributes"] }
        #expect(bodies.map(\.["ids"].texts.count) == [100, 100, 50])
        #expect(bodies.flatMap(\.["ids"].texts) == ids(0..<250))
        #expect(bodies.allSatisfy { $0["patch"] == ["tags": ["add": ["New tag"], "remove": ["old"]]] })
        #expect(Set(result.changed) == Set(ids(0..<250)).subtracting(["f150"]))
        #expect(result.refused == [.init(id: "f150", reason: .missing)])
        #expect(result.failure == nil)
    }

    @Test
    func aPartThatFailsEndsTheChange() async throws {
        let server = try await StubServer { request in
            Self.ids(in: request).first == "f100" ? .status(500) : Self.answer(request)
        }

        let result = try await Connection.sample(server).moveToTrash(files: ids(0..<250), in: home)

        #expect(server.requests.map(\.target) == Array(repeating: "/api/v1/g/home/files/bulk-delete", count: 2))
        #expect(Set(result.changed) == Set(ids(0..<100)))
        #expect(result.failure == .server)
    }
}
