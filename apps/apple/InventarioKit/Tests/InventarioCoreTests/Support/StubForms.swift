import CryptoKit
import Foundation

/// The part of a server that a form talks to: drafts, the items that they become, and the files of both. It follows
/// the rules of go/apiserver/commodity_drafts.go. The UI tests use it, too.
final class StubForms: Sendable {
    /// What happens to a request in the place of the right answer.
    enum Mishap: Sendable {
        /// The server does what it was asked for, and the answer gets lost.
        case lostAnswer
        /// The request does not arrive.
        case lostRequest
        /// The server refuses it with this status.
        case refusal(Int)
    }

    struct File: Sendable {
        let id: String
        let name: String
        let type: String
        let sum: String
        /// What it is attached to, such as `commodity 1`, with the group there.
        var links: [String: String] = [:]
    }

    private struct Draft {
        let id: String
        let key: String
        var revision = 1
        var values: [String: Any]
        var item: String?
        var promotionKey: String?
    }

    private struct State {
        var items: [String: [String: Any]] = [:]
        var drafts: [Draft] = []
        var files: [File] = []
        /// By the method and the end of the path, each for one request.
        var mishaps: [(request: String, Mishap)] = []
        /// The items that are lent out.
        var lent: Set<String> = []
        /// What the recognition finds. Nil while the server has none.
        var scan: String?
        /// The files of each review by its key.
        var reviews: [String: [[String]]] = [:]
        var count = 0

        mutating func newID(_ kind: String) -> String {
            count += 1
            return "\(kind)-\(count)"
        }
    }

    /// Only `locked` uses it. A JSON object of any content cannot be in a mutex.
    nonisolated(unsafe) private var state = State()
    private let lock = NSLock()
    private let slug: String
    /// Is told which draft has become which item.
    private let onPromotion: @Sendable (_ draft: String, _ item: String) -> Void

    init(slug: String = "home", onPromotion: @escaping @Sendable (String, String) -> Void = { _, _ in }) {
        self.slug = slug
        self.onPromotion = onPromotion
    }

    private func locked<Value>(_ body: (inout State) -> Value) -> Value { lock.withLock { body(&state) } }

    // MARK: - What a test does and sees

    /// The next request with this method and end of the path, such as `POST promote`, goes wrong.
    func next(_ request: String, _ mishap: Mishap) {
        locked { $0.mishaps.append((request, mishap)) }
    }

    /// Puts an item there, or changes one, as somebody else would do it.
    func putItem(_ id: String, _ json: String) {
        let new = Self.object(Data(json.utf8))
        locked { state in
            var item = state.items[id] ?? ["revision": 0, "count": 1, "status": "in_use", "short_name": ""]
            item.merge(new) { $1 }
            item["revision"] = (item["revision"] as? Int ?? 0) + 1
            state.items[id] = item
        }
    }

    /// Changes values of an open draft, as somebody else would do it.
    func changeDraft(_ id: String, _ json: String) {
        let new = Self.object(Data(json.utf8))
        locked { state in
            guard let index = state.drafts.firstIndex(where: { $0.id == id }) else { return }
            state.drafts[index].values.merge(new) { $1 }
            state.drafts[index].revision += 1
        }
    }

    /// Puts an open draft there and returns its id.
    func putDraft(_ json: String) -> String {
        let new = Self.object(Data(json.utf8))
        return locked { state in
            let draft = Draft(id: state.newID("draft"), key: UUID().uuidString, values: new)
            state.drafts.append(draft)
            return draft.id
        }
    }

    func deleteDrafts() { locked { $0.drafts = [] } }
    func deleteItems() { locked { $0.items = [:] } }
    func lend(_ item: String) { locked { _ = $0.lent.insert(item) } }

    /// The record of an item as JSON with its fields in the order of their names.
    func item(_ id: String) -> String? { locked { $0.items[id] }.map(Self.json) }
    var items: [String] { locked { $0.items.keys.sorted() } }
    /// The ids and the names of the drafts that are open, the last one first.
    var openDrafts: [(id: String, name: String)] {
        locked { $0.drafts.filter { $0.item == nil }.reversed().map { ($0.id, $0.values["name"] as? String ?? "") } }
    }
    /// The values of the drafts that are open.
    var drafts: [String] { locked { $0.drafts.filter { $0.item == nil }.map { Self.json($0.values) } } }
    var files: [File] { locked { $0.files } }

    // MARK: - The answers

    /// Nil for a request that is not about a form. `path` has no query.
    func answer(_ request: StubServer.Request) -> Reply? {
        let path = String(request.target.prefix { $0 != "?" })
        let parts = path.split(separator: "/").map(String.init)
        guard parts.starts(with: ["api", "v1", "g", slug]) else { return nil }
        let mishap = locked { state in
            state.mishaps.firstIndex { mishap in
                let words = mishap.request.split(separator: " ")
                return words.first.map(String.init) == request.method && parts.last == words.last.map(String.init)
            }.map { state.mishaps.remove(at: $0).1 }
        }
        switch mishap {
        case .lostRequest: return .hangUp
        case .refusal(let status): return .status(status, "{}")
        case .lostAnswer:
            _ = answer(request, Array(parts.dropFirst(4)))
            return .hangUp
        case nil: return answer(request, Array(parts.dropFirst(4)))
        }
    }

    private func answer(_ request: StubServer.Request, _ parts: [String]) -> Reply? {
        let body = Self.object(request.body)["data"] as? [String: Any] ?? [:]
        let attributes = body["attributes"] as? [String: Any] ?? [:]
        switch (request.method, parts.first, parts.count) {
        case ("POST", "drafts", 1): return newDraft(attributes)
        case ("GET", "drafts", 2): return readDraft(parts[1])
        case ("PUT", "drafts", 2): return saveDraft(parts[1], attributes)
        case ("DELETE", "drafts", 2): return discardDraft(parts[1])
        case ("POST", "drafts", 3):
            return promote(parts[1], attributes, Self.object(request.body)["meta"] as? [String: Any] ?? [:])
        case ("GET", "commodities", 2): return readItem(parts[1])
        case ("PUT", "commodities", 2): return saveItem(parts[1], attributes)
        default: return otherAnswer(request, parts, attributes)
        }
    }

    private func otherAnswer(
        _ request: StubServer.Request, _ parts: [String], _ attributes: [String: Any]
    ) -> Reply? {
        switch (request.method, parts.first, parts.count) {
        case ("GET", "loans", 2):
            let lent = locked { $0.lent.map { "\"\($0)\": 1" } }
            return .json("{\"data\": {\(lent.joined(separator: ","))}}")
        case ("GET", "services", 2): return .json(#"{"data": {}}"#)
        case ("POST", "uploads", 2): return upload(request.body)
        case ("POST", "files", 3): return attach(parts[1], attributes)
        case ("GET", "files", 1): return list(request.target)
        case ("POST", "commodities", 2) where parts[1] == "scan":
            return locked { $0.scan }.map { .json($0) } ?? .status(503, "{}")
        case ("POST", "intake", 2): return startReview(attributes)
        case ("POST", "sellers", 1):
            return .status(201, Self.json(["data": ["id": "seller-new", "attributes": attributes]]))
        default: return nil
        }
    }

    private func newDraft(_ attributes: [String: Any]) -> Reply {
        let key = attributes["client_key"] as? String ?? ""
        let values = attributes["values"] as? [String: Any] ?? [:]
        return locked { state in
            if let old = state.drafts.first(where: { $0.key == key }) { return .status(200, Self.json(of: old)) }
            let draft = Draft(id: state.newID("draft"), key: key, values: values)
            state.drafts.append(draft)
            return .status(201, Self.json(of: draft))
        }
    }

    private func readDraft(_ id: String) -> Reply {
        locked { state in
            state.drafts.first { $0.id == id }.map { .json(Self.json(of: $0)) } ?? .status(404, "{}")
        }
    }

    private func saveDraft(_ id: String, _ attributes: [String: Any]) -> Reply {
        locked { state in
            guard let index = state.drafts.firstIndex(where: { $0.id == id }) else { return .status(404, "{}") }
            let draft = state.drafts[index]
            guard draft.item == nil, draft.revision == attributes["revision"] as? Int else {
                return .status(409, "{}")
            }
            state.drafts[index].values = attributes["values"] as? [String: Any] ?? [:]
            state.drafts[index].revision += 1
            return .json(Self.json(of: state.drafts[index]))
        }
    }

    private func discardDraft(_ id: String) -> Reply {
        locked { state in
            guard let index = state.drafts.firstIndex(where: { $0.id == id }) else { return .status(404, "{}") }
            guard state.drafts[index].item == nil else { return .status(409, "{}") }
            state.drafts.remove(at: index)
            return .status(204, "")
        }
    }

    private func promote(_ id: String, _ attributes: [String: Any], _ meta: [String: Any]) -> Reply {
        let key = meta["promotion_key"] as? String
        let (reply, item): (Reply, String?) = locked { state in
            guard let index = state.drafts.firstIndex(where: { $0.id == id }) else { return (.status(404, "{}"), nil) }
            let draft = state.drafts[index]
            if let item = draft.item {
                guard draft.promotionKey == key, let record = state.items[item] else {
                    return (.status(409, "{}"), nil)
                }
                return (.json(Self.json(record, of: item)), nil)
            }
            guard draft.revision == meta["revision"] as? Int else { return (.status(409, "{}"), nil) }
            let item = state.newID("item")
            state.items[item] = attributes.merging(["revision": 1]) { $1 }
            state.drafts[index].item = item
            state.drafts[index].promotionKey = key
            state.drafts[index].values = [:]
            state.drafts[index].revision += 1
            for file in state.files.indices {
                if let group = state.files[file].links.removeValue(forKey: "draft \(id)") {
                    state.files[file].links["commodity \(item)"] = group
                }
            }
            return (.status(201, Self.json(state.items[item] ?? [:], of: item)), item)
        }
        if let item { onPromotion(id, item) }
        return reply
    }

    private func readItem(_ id: String) -> Reply? {
        locked { state in state.items[id].map { .json(Self.json($0, of: id)) } }
    }

    private func saveItem(_ id: String, _ attributes: [String: Any]) -> Reply? {
        locked { state in
            guard let old = state.items[id] else { return nil }
            guard attributes["revision"] as? Int == old["revision"] as? Int else { return .status(409, "{}") }
            let hasWarranty = ["warranty_expires_at", "warranty_notes"].contains { old[$0] as? String ?? "" != "" }
            let becomesSeveral = old["count"] as? Int == 1 && attributes["count"] as? Int ?? 1 > 1
            if becomesSeveral, hasWarranty || state.lent.contains(id) { return .status(422, "{}") }
            var new = attributes
            new["revision"] = (old["revision"] as? Int ?? 0) + 1
            // A field that was cleared is gone.
            new["custom_fields"] = (new["custom_fields"] as? [String: Any])?.filter { !($0.value is NSNull) }
            state.items[id] = new
            return .json(Self.json(new, of: id))
        }
    }

    private func upload(_ form: Data) -> Reply {
        let head = form.firstRange(of: Data("\r\n\r\n".utf8)) ?? form.startIndex..<form.startIndex
        let text = String(bytes: form[..<head.lowerBound], encoding: .utf8) ?? ""
        let end = form.range(of: Data("\r\n--".utf8), options: .backwards)?.lowerBound ?? form.endIndex
        let content = form[head.upperBound..<max(end, head.upperBound)]
        let name = text.components(separatedBy: "filename=\"").last?.components(separatedBy: "\"").first ?? ""
        let type = text.components(separatedBy: "Content-Type: ").last?.components(separatedBy: "\r\n").first ?? ""
        let sum = SHA256.hash(data: content).map { String(format: "%02x", $0) }.joined()
        return locked { state in
            let file = File(id: state.newID("file"), name: name, type: type, sum: sum)
            state.files.insert(file, at: 0)
            return .status(201, Self.json(Self.row(file)))
        }
    }

    private func attach(_ id: String, _ link: [String: Any]) -> Reply {
        locked { state in
            let target = "\(link["entity_type"] ?? "") \(link["entity_id"] ?? "")"
            if let index = state.files.firstIndex(where: { $0.id == id }) {
                state.files[index].links[target] = link["meta"] as? String
            } else {
                let file = File(id: id, name: "", type: "", sum: "", links: [target: link["meta"] as? String ?? ""])
                state.files.append(file)
            }
            return .status(201, "{}")
        }
    }

    private func list(_ target: String) -> Reply {
        let query = URLComponents(string: target)?.queryItems ?? []
        func value(_ name: String) -> String? { query.first { $0.name == name }?.value }
        let entity = value("linked_entity_id").map { "\(value("linked_entity_type") ?? "") \($0)" }
        let rows = locked { state in
            state.files.filter { file in entity.map { file.links[$0] != nil } ?? true }.map(Self.row)
        }
        return .json(Self.json(["data": rows, "meta": ["total": rows.count]]))
    }

}

// MARK: - Recognition

extension StubForms {
    /// The server has a recognition from now on, which finds these products. Each one has its fields as JSON, such as
    /// `"name": {"value": "Drill"}`.
    func recognizes(_ products: String...) {
        let items = products.map { "{\"fields\": {\($0)}}" }.joined(separator: ",")
        let list = products.count > 1 ? ", \"items\": [\(items)]" : ""
        locked { $0.scan = "{\"data\": {\"attributes\": {\"fields\": {\(products.first ?? "")}\(list)}}}" }
    }

    /// The files that each review reads together.
    var reviews: [[[String]]] { locked { Array($0.reviews.values) } }

    var reviewIDs: [String] { locked { $0.reviews.keys.map(Self.reviewID) } }

    private static func reviewID(_ key: String) -> String { "review-\(key)" }

    /// The same key gives the same review, whatever comes with it.
    private func startReview(_ attributes: [String: Any]) -> Reply {
        let key = attributes["client_key"] as? String ?? ""
        let sources = attributes["sources"] as? [[String: Any]] ?? []
        locked { state in
            if state.reviews[key] == nil {
                state.reviews[key] = sources.map { $0["file_ids"] as? [String] ?? [] }
            }
        }
        return .status(201, Self.json(["data": ["id": Self.reviewID(key), "type": "intake_sessions"]]))
    }
}

// MARK: - JSON

extension StubForms {
    private static func row(_ file: File) -> [String: Any] {
        let links = file.links.keys.map { target -> [String: Any] in
            let words = target.split(separator: " ").map(String.init)
            return ["id": target, "entity_type": words[0], "entity_id": words[1]]
        }
        return [
            "id": file.id, "type": "files",
            "attributes": [
                "title": file.name, "mime_type": file.type, "category": file.links.values.first ?? "images",
                "sha256": file.sum, "links": links, "created_at": Date().formatted(.iso8601)
            ] as [String: Any]
        ]
    }

    private static func json(of draft: Draft) -> String {
        var attributes: [String: Any] = ["revision": draft.revision, "values": draft.values]
        attributes["promoted_commodity_id"] = draft.item
        return json(["data": ["id": draft.id, "type": "commodity_drafts", "attributes": attributes]])
    }

    private static func json(_ record: [String: Any], of item: String) -> String {
        json(["data": ["id": item, "type": "commodities", "attributes": record], "meta": [String: Any]()])
    }

    private static func json(_ value: [String: Any]) -> String {
        let data = try? JSONSerialization.data(withJSONObject: value, options: [.sortedKeys, .withoutEscapingSlashes])
        return String(bytes: data ?? Data(), encoding: .utf8) ?? "{}"
    }

    private static func object(_ data: Data) -> [String: Any] {
        (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] ?? [:]
    }
}
