import Foundation
import Testing

@testable import InventarioCore

/// The review of scanned files, on a server where the other members of the inventory work, too.
@Suite(.timeLimit(.minutes(5)))
struct ScanReviewTests {
    private let home = Inventory.sample("home")

    /// A review whose candidates are `id`, `id+` for a chosen one, `id=draft` for one with a draft, and `id!` for one
    /// whose draft could not be made.
    private static func review(_ state: String, _ candidates: String...) -> String {
        let rows = candidates.map { text in
            let parts = text.split(separator: "=").map(String.init)
            let id = parts[0].filter(\.isLetter)
            let draft = parts.count > 1 ? #", "draft_id": "\#(parts[1])""# : ""
            return """
                {"id": "\(id)", "fields": {"name": {"value": "Thing \(id)", "confidence": 0.9}},
                 "selected": \(text.contains("+")), "outcome": "\(text.contains("!") ? "failed" : "pending")"\(draft)}
                """
        }
        return """
            {"data": {"id": "s1", "attributes": {"state": "\(state)", "candidates": [\(rows.joined(separator: ","))],
             "sources": []}}}
            """
    }

    private func read(_ json: String) throws -> ScanReview { try ScanReview(try JSONValue(json: Data(json.utf8))) }

    /// A server that shows `latest` to a read, and `result` after the drafts were made.
    private func server(_ latest: String, _ result: String = "{}") async throws -> StubServer {
        try await StubServer { .json($0.method == "GET" ? latest : result) }
    }

    // MARK: - Reading

    @Test
    func aReviewSaysWhatWasFound() async throws {
        let server = try await StubServer { _ in
            .json(
                """
                {"data": {"id": "s1", "type": "intake_sessions", "attributes": {"state": "review",
                 "candidates": [
                  {"id": "a", "fields": {"name": {"value": " Drill ", "confidence": 0.9}}, "selected": true,
                   "outcome": "pending", "draft_id": null},
                  {"id": "b", "fields": {}, "selected": false, "outcome": "failed", "error_code": "invalid_values"},
                  {"id": "c", "fields": {"name": {"value": "Hammer"}}, "selected": true, "outcome": "created",
                   "draft_id": "d1"}],
                 "sources": [
                  {"id": "1", "status": "scanned", "error_code": "", "files": [{"title": "Receipt"}]},
                  {"id": "2", "status": "failed", "error_code": "no_details",
                   "files": [{"title": "", "path": "garden"}, {"title": "Wall", "path": "img-2"}, {}]},
                  {"id": "3", "status": "failed", "error_code": "provider_timeout", "files": null}]}}}
                """
            )
        }

        let review = try await Connection.sample(server).review("s1", in: home)

        #expect(server.targets == ["GET /api/v1/g/home/intake/sessions/s1"])
        #expect(!review.isProcessing)
        #expect(review.candidates.map(\.name) == ["Drill", "", "Hammer"])
        #expect(review.candidates.map(\.isChosen) == [true, false, true])
        #expect(review.candidates.map(\.draft) == [nil, nil, "d1"])
        #expect(review.open.map(\.id) == ["a", "b"])
        // Nobody wants a draft of the failed one any more.
        #expect(review.candidates.map(\.hasFailed) == [false, true, false])
        #expect(!review.hasFailedDrafts)
        #expect(
            review.unread == [
                ScanReview.Unread(files: ["garden", "Wall"], isWithoutItems: true),
                ScanReview.Unread(files: [], isWithoutItems: false)
            ]
        )
    }

    @Test
    func aNewReviewHasNothingYet() throws {
        let review = try read(
            #"{"data": {"id": "s1", "attributes": {"state": "processing", "candidates": null, "sources": null}}}"#
        )

        #expect(review.isProcessing)
        #expect(review.candidates.isEmpty)
        #expect(review.unread.isEmpty)
        #expect(throws: Failure.unexpected) { try read(#"{"data": {"id": "s1", "attributes": {}}}"#) }
    }

    @Test
    func aChoiceSaysOnlyWhatHasChanged() async throws {
        let server = try await StubServer { _ in
            .json(#"{"data": {"id": "a", "attributes": {"id": "a", "selected": true, "outcome": "pending"}}}"#)
        }

        let candidate = try await Connection.sample(server).choose("a", true, in: "s1", of: home)

        #expect(server.targets == ["PATCH /api/v1/g/home/intake/sessions/s1/candidates/a"])
        let body = try JSONValue(json: try #require(server.requests.first).body)
        #expect(body == ["data": ["type": "intake_candidates", "attributes": ["selected": true]]])
        #expect(candidate.isChosen)
        #expect(candidate.id == "a")
    }

    // MARK: - The drafts

    @Test
    func theChosenOnesBecomeDrafts() async throws {
        let before = Self.review("review", "a+", "b", "c+=old")
        let server = try await server(before, Self.review("done", "a+=new", "b", "c+=old"))

        let result = try await Connection.sample(server).createDrafts(from: try read(before), in: home)

        #expect(result.candidates.map(\.draft) == ["new", nil, "old"])
        #expect(
            server.targets == [
                "GET /api/v1/g/home/intake/sessions/s1", "POST /api/v1/g/home/intake/sessions/s1/drafts"
            ]
        )
    }

    /// Somebody else has changed the choice, has made a draft, or has let the server read a file again.
    @Test(arguments: [
        review("review", "a", "b+"), review("review", "a+", "b+"), review("review", "a+=new", "b"),
        review("review", "b"), review("review", "a+", "b", "c"), review("processing", "a+", "b"),
        review("review", "b", "a+")
    ])
    func aReviewThatHasChangedMakesNoDrafts(latest: String) async throws {
        let server = try await server(latest)
        let shown = try read(Self.review("review", "a+", "b"))

        await #expect(throws: Failure.batchChanged) {
            try await Connection.sample(server).createDrafts(from: shown, in: home)
        }

        #expect(server.targets.map { $0.prefix { $0 != " " } } == ["GET"])
    }

    /// Somebody was between the look at the review and the drafts.
    @Test(arguments: [
        review("done", "a+=new", "b+=other"), review("done", "a", "b+=other"), review("review", "a", "b"),
        review("done", "b"), review("review", "a+!", "b+=other")
    ])
    func draftsThatNobodyHasChosenAreReported(result: String) async throws {
        let shown = Self.review("review", "a+", "b")
        let server = try await server(shown, result)

        await #expect(throws: Failure.batchChanged) {
            try await Connection.sample(server).createDrafts(from: try read(shown), in: home)
        }

        #expect(server.targets.count == 2)
    }

    /// The server goes on with the others when it cannot make one.
    @Test
    func aDraftThatCouldNotBeMadeIsNoChange() async throws {
        let shown = Self.review("review", "a+", "b+", "c")
        let server = try await server(shown, Self.review("review", "a+=new", "b+!", "c"))

        let result = try await Connection.sample(server).createDrafts(from: try read(shown), in: home)

        #expect(result.hasFailedDrafts)
        #expect(result.open.map(\.id) == ["b", "c"])
    }
}
