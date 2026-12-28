import Foundation
import Synchronization

/// The Inbox of the inventories "Home" and "Library" on a `StubInventario`, with the reviews of scanned files. It
/// follows the rules of go/services/intake_service.go.
final class StubInbox: Sendable {
    struct Candidate {
        let id: String
        var name: String
        var isChosen = true
        var draft: String?
        /// Whether no draft can be made of it.
        var isBroken = false
        /// Whether the server has tried it.
        var hasFailed = false
    }

    struct Review {
        let id: String
        /// How many looks find the server at work.
        var looksUntilDone = 0
        var candidates: [Candidate] = []
        /// The names of the files that the server could not read, each with the reason.
        var unread: [(file: String, reason: String)] = []

        fileprivate var isOpen: Bool { !unread.isEmpty || candidates.contains { $0.isChosen && $0.draft == nil } }
    }

    private struct Item {
        let id: String
        let name: String
        let type: String
    }

    private struct State {
        /// The items that need a review.
        var items: [Item] = []
        var reviews: [Review] = []
    }

    private let state = Mutex(State())
    private let forms: StubForms

    init(forms: StubForms) { self.forms = forms }

    // MARK: - What a test does

    func add(item id: String, _ name: String, type: String) {
        state.withLock { $0.items.append(Item(id: id, name: name, type: type)) }
    }

    /// Puts a review there, or changes one as another member would do it.
    func put(_ review: Review) {
        state.withLock { state in
            state.reviews.removeAll { $0.id == review.id }
            state.reviews.insert(review, at: 0)
        }
    }

    func review(_ id: String) -> Review? { state.withLock { $0.reviews.first { $0.id == id } } }

    // MARK: - The answers

    /// Nil for a request about something else.
    func answer(_ request: StubServer.Request, _ path: String) -> Reply? {
        let parts = path.split(separator: "/").dropFirst(3).map(String.init)
        guard parts.count > 1, ["home", "library"].contains(parts[0]) else { return nil }
        switch (request.method, parts[1], parts.count) {
        case ("GET", "inbox", 2):
            return page(URLComponents(string: request.target)?.queryItems ?? [], hasDrafts: parts[0] == "home")
        case ("POST", "intake", 3) where parts[2] == "sessions":
            // The camera and Files start the same kind of review. A retry keeps the choices already made.
            guard let reply = forms.answer(request) else { return nil }
            let ids = forms.reviewIDs
            state.withLock { state in
                for id in ids where !state.reviews.contains(where: { $0.id == id }) {
                    state.reviews.insert(Review(id: id, candidates: [Candidate(id: "1", name: "Lamp")]), at: 0)
                }
            }
            return reply
        case ("GET", "intake", 4): return look(at: parts[3])
        case ("PATCH", "intake", 6):
            return choose(parts[5], in: parts[3], isChosen: request.text.contains(#""selected":true"#))
        case ("POST", "intake", 5): return createDrafts(of: parts[3])
        default: return nil
        }
    }

    private func page(_ query: [URLQueryItem], hasDrafts: Bool) -> Reply {
        let state = state.withLock { $0 }
        func entry(_ kind: String, _ id: String, _ title: String, _ reason: String, _ more: String = "") -> String {
            #"{"kind": "\#(kind)", "id": "\#(id)", "title": "\#(title)", "reasons": ["\#(reason)"]\#(more)}"#
        }
        let drafts = forms.openDrafts.map { entry("draft", $0.id, $0.name, "draft") }
        let items = state.items.map { item in
            entry("commodity", item.id, item.name, "item_draft", #", "item_type": "\#(item.type)""#)
        }
        let reviews = state.reviews.filter(\.isOpen).map { review in
            entry("intake_session", review.id, "", "intake", #", "updated_at": "2026-12-26T10:15:30Z""#)
        }
        let entries = switch query.first(where: { $0.name == "reason" })?.value {
        case "draft": drafts
        case "item_draft": items
        case "intake": reviews
        default: drafts + items + reviews
        }
        func number(_ name: String) -> Int { query.first { $0.name == name }?.value.flatMap(Int.init) ?? 1 }
        let (page, size) = (number("page"), number("per_page"))
        let rows = entries.dropFirst((page - 1) * size).prefix(size).joined(separator: ",")
        return .json(#"{"data": [\#(rows)], "meta": {"entries": \#(entries.count)}}"#)
    }

    private func look(at id: String) -> Reply {
        changing(id) { review in
            defer { review.looksUntilDone = max(0, review.looksUntilDone - 1) }
            return .json(Self.json(review))
        }
    }

    private func choose(_ candidate: String, in id: String, isChosen: Bool) -> Reply {
        changing(id) { review in
            guard let index = review.candidates.firstIndex(where: { $0.id == candidate }) else { return .status(404) }
            guard review.candidates[index].draft == nil else { return .status(409) }
            review.candidates[index].isChosen = isChosen
            return .json(#"{"data": {"attributes": \#(Self.json(review.candidates[index]))}}"#)
        }
    }

    private func createDrafts(of id: String) -> Reply {
        changing(id) { review in
            for index in review.candidates.indices {
                let candidate = review.candidates[index]
                guard candidate.isChosen, candidate.draft == nil else { continue }
                review.candidates[index].hasFailed = candidate.isBroken
                if candidate.isBroken { continue }
                review.candidates[index].draft = forms.putDraft(#"{"name": "\#(candidate.name)"}"#)
            }
            return .json(Self.json(review))
        }
    }

    private func changing(_ id: String, _ body: (inout Review) -> Reply) -> Reply {
        state.withLock { state in
            guard let index = state.reviews.firstIndex(where: { $0.id == id }) else { return .status(404) }
            return body(&state.reviews[index])
        }
    }

    private static func json(_ review: Review) -> String {
        let isProcessing = review.looksUntilDone > 0
        let candidates = isProcessing ? [] : review.candidates.map(json)
        let sources = review.unread.map {
            #"{"status": "failed", "error_code": "\#($0.reason)", "files": [{"title": "\#($0.file)"}]}"#
        }
        return """
            {"data": {"id": "\(review.id)", "type": "intake_sessions", "attributes": {
              "state": "\(isProcessing ? "processing" : "review")",
              "candidates": [\(candidates.joined(separator: ","))], "sources": [\(sources.joined(separator: ","))]}}}
            """
    }

    private static func json(_ candidate: Candidate) -> String {
        """
        {"id": "\(candidate.id)", "fields": {"name": {"value": "\(candidate.name)", "confidence": 0.9}},
         "selected": \(candidate.isChosen), "outcome": "\(candidate.hasFailed ? "failed" : "pending")",
         "draft_id": \(candidate.draft.map { "\"\($0)\"" } ?? "null")}
        """
    }
}
