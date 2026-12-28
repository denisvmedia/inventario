import CryptoKit
import Foundation
import Synchronization

/// The files of the inventories "Home" and "Library", with those that a test sends or changes.
final class StubFiles: Sendable {
    struct File: Sendable {
        let id: String
        var name: String
        let type: String
        var sum = ""
        /// The ids of the items and areas that have it.
        var items: Set<String> = []
        /// "images", "documents" or "other".
        var kind = "images"
        var about = ""
        /// The slugs of its tags.
        var tags: [String] = []
        var isBackup = false
        var added = Date()
    }

    private struct State {
        var files: [File]
        /// The tags of files, by their slugs.
        var tags = ["manual": "Manual", "receipt": "Receipt"]
        /// The keys of the reviews that somebody has started.
        var reviews: [String] = []
    }

    private static let samples = [
        File(id: "71", name: "Invoice of the shop.pdf", type: "application/pdf", kind: "documents", tags: ["receipt"]),
        File(id: "67", name: "Bicycle in the garden", type: "image/jpeg"),
        File(
            id: "73", name: "Service book of the bicycle, all pages in one file.pdf", type: "application/pdf",
            kind: "documents", tags: ["manual"]
        ),
        File(id: "14", name: "Frame number", type: "image/jpeg", items: ["2"]),
        File(id: "74", name: "Lease.pdf", type: "application/pdf", items: ["office", "7"], kind: "documents"),
        File(id: "75", name: "Backup of November.xml", type: "application/xml", kind: "other", isBackup: true)
    ]

    /// More than one page of a list has room for.
    private static let papers = (1...44).map { number in
        File(id: String(500 + number), name: "Paper \(number).pdf", type: "application/pdf", kind: "documents")
    }

    private let state: Mutex<State>

    init(_ files: [File] = samples + papers) { state = Mutex(State(files: files)) }

    // MARK: - What a test wants to know

    /// The names of the files that were attached to an item or an area, in this order.
    func names(of item: String) -> [String] {
        state.withLock { $0.files.filter { $0.items.contains(item) }.map(\.name) }
    }

    /// The first file with this name.
    func file(_ name: String) -> File? { state.withLock { $0.files.first { $0.name == name } } }

    var reviews: [String] { state.withLock { $0.reviews } }

    /// A draft has become an item, which has its files from now on.
    func move(from draft: String, to item: String) {
        state.withLock { state in
            for index in state.files.indices where state.files[index].items.remove(draft) != nil {
                state.files[index].items.insert(item)
            }
        }
    }

    /// Somebody else has deleted it.
    func delete(_ name: String) { state.withLock { $0.files.removeAll { $0.name == name } } }

    // MARK: - The answers

    /// Nil for a request that is not about files. `path` has no query.
    func answer(_ request: StubServer.Request, _ path: String) -> Reply? {
        let parts = path.split(separator: "/").map(String.init)
        guard parts.starts(with: ["api", "v1", "g"]), parts.count > 4, ["home", "library"].contains(parts[3]) else {
            return nil
        }
        let items = URLComponents(string: request.target)?.queryItems ?? []
        let query = Dictionary(items.map { ($0.name, $0.value ?? "") }) { $1 }
        let rest = Array(parts.dropFirst(4))
        if request.method == "GET" { return read(rest, query) }
        return parts[3] == "home" ? change(request.method, rest, request.body) : nil
    }

    private func read(_ path: [String], _ query: [String: String]) -> Reply? {
        switch path {
        case ["tags"] where query["kind"] == "file":
            let tags = state.withLock { $0.tags }.sorted { $0.value < $1.value }
                .map { ["id": $0.key, "slug": $0.key, "label": $0.value] }
            return .json(Self.text(["data": tags, "meta": ["total": tags.count]]))
        case ["files"]:
            let files = state.withLock { $0.files }
            if let item = query["linked_entity_id"] {
                let more = files.filter { $0.items.contains(item) && $0.id != "14" }.map { Self.text(row($0)) }
                return .json(StubItemPage.files(of: item, more: more))
            }
            return .json(list(files.filter { matches($0, query) }, query))
        case _ where path.first == "files" && path.count == 2:
            return state.withLock { $0.files.first { $0.id == path[1] } }.map { file in
                var row = row(file)
                row["meta"] = ["signed_urls": links(to: [file])]
                return .json(Self.text(row))
            }
        default: return nil
        }
    }

    private func change(_ method: String, _ path: [String], _ body: Data) -> Reply? {
        let data = ((try? JSONSerialization.jsonObject(with: body)) as? [String: Any])?["data"] as? [String: Any]
        let fields = data?["attributes"] as? [String: Any] ?? [:]
        switch (method, path.first, path.count) {
        case ("POST", "uploads", _): return .status(201, Self.text(row(take(body))))
        case ("POST", "intake", 2):
            state.withLock { $0.reviews.append(fields["client_key"] as? String ?? "") }
            return .status(201, #"{"data": {"id": "review", "attributes": {}}}"#)
        case ("POST", "files", 2): return .json(changeSeveral(path[1], fields))
        case ("POST", "files", 3): return .status(201, attach(path[1], fields))
        case ("DELETE", "files", 4): return .status(detach(path[3]) ? 204 : 404)
        case ("DELETE", "files", 2): return .status(remove(path[1]) ? 204 : 404)
        case ("PUT", "files", 2): return edit(path[1], fields)
        default: return nil
        }
    }

    // MARK: - The list

    private func matches(_ file: File, _ query: [String: String]) -> Bool {
        let search = query["search"] ?? ""
        let owners = file.items.map(Self.name)
        let tags = query["tags"]?.split(separator: ",").map(String.init) ?? []
        return (search.isEmpty || ([file.name] + owners).contains { $0.localizedStandardContains(search) })
            && (query["category"].map { $0 == file.kind } ?? true) && tags.allSatisfy(file.tags.contains)
    }

    private func list(_ files: [File], _ query: [String: String]) -> String {
        let (page, size) = (Int(query["page"] ?? "") ?? 1, Int(query["limit"] ?? "") ?? 20)
        let rows = Array(files.dropFirst((page - 1) * size).prefix(size))
        return Self.text(
            ["data": rows.map(row), "meta": ["total": files.count, "signed_urls": links(to: rows)] as [String: Any]]
        )
    }

    private func links(to files: [File]) -> [String: Any] {
        Dictionary(uniqueKeysWithValues: files.map { file in
            let small = "/api/v1/files/download/thumbnails/\(file.id)/medium"
            let thumbnails = file.type.hasPrefix("image/") ? ["medium": small] : [:]
            let url = "/api/v1/files/download/files/\(file.id)"
            return (file.id, ["url": url, "thumbnails": thumbnails] as [String: Any])
        })
    }

    private func row(_ file: File) -> [String: Any] {
        var links = file.items.sorted().map { item in
            [
                "id": "\(file.id)-\(item)", "entity_type": Self.isItem(item) ? "commodity" : "area",
                "entity_id": item, "entity_name": Self.name(of: item)
            ]
        }
        if file.isBackup { links.append(["id": "backup", "entity_type": "export", "entity_id": "backup"]) }
        let attributes: [String: Any] = [
            "title": file.name, "mime_type": file.type, "category": file.kind, "size_bytes": 182_133,
            "description": file.about, "tags": file.tags, "sha256": file.sum, "links": links,
            "created_at": file.added.formatted(.iso8601)
        ]
        return ["id": file.id, "type": "files", "attributes": attributes]
    }

    /// The id of an item is a number, or begins with "item-" when a test has added it. The one of an area is a word.
    private static func isItem(_ id: String) -> Bool { Int(id) != nil || id.hasPrefix("item-") }

    private static func name(of id: String) -> String {
        StubItems.all.first { String($0.id) == id }?.name ?? StubItems.areas.first { $0.id == id }?.name ?? "New item"
    }

    private static func text(_ value: [String: Any]) -> String {
        let data = (try? JSONSerialization.data(withJSONObject: value)) ?? Data()
        return String(bytes: data, encoding: .utf8) ?? "{}"
    }

    // MARK: - The changes

    /// Takes the only part of the form.
    private func take(_ form: Data) -> File {
        let head = form.firstRange(of: Data("\r\n\r\n".utf8)) ?? form.startIndex..<form.startIndex
        let text = String(bytes: form[..<head.lowerBound], encoding: .utf8) ?? ""
        let end = form.range(of: Data("\r\n--".utf8), options: .backwards)?.lowerBound ?? form.endIndex
        let content = form[head.upperBound..<max(end, head.upperBound)]
        let name = text.components(separatedBy: "filename=\"").last?.components(separatedBy: "\"").first ?? ""
        let type = text.components(separatedBy: "Content-Type: ").last?.components(separatedBy: "\r\n").first ?? ""
        let sum = SHA256.hash(data: content).map { String(format: "%02x", $0) }.joined()
        return state.withLock { state in
            let file = File(id: String(100 + state.files.count), name: name, type: type, sum: sum)
            state.files.insert(file, at: 0)
            return file
        }
    }

    private func attach(_ id: String, _ link: [String: Any]) -> String {
        state.withLock { state in
            guard let index = state.files.firstIndex(where: { $0.id == id }) else { return }
            state.files[index].items.insert(link["entity_id"] as? String ?? "")
            state.files[index].kind = link["meta"] as? String ?? ""
        }
        return "{}"
    }

    /// False for a link that this server has not made.
    private func detach(_ link: String) -> Bool {
        state.withLock { state in
            for index in state.files.indices {
                for item in state.files[index].items where link == "\(state.files[index].id)-\(item)" {
                    state.files[index].items.remove(item)
                    return true
                }
            }
            return false
        }
    }

    private func remove(_ id: String) -> Bool {
        state.withLock { state in
            let count = state.files.count
            state.files.removeAll { $0.id == id }
            return state.files.count < count
        }
    }

    private func edit(_ id: String, _ fields: [String: Any]) -> Reply {
        state.withLock { state in
            guard let index = state.files.firstIndex(where: { $0.id == id }) else { return .status(404) }
            state.files[index].name = fields["title"] as? String ?? ""
            state.files[index].about = fields["description"] as? String ?? ""
            state.files[index].kind = fields["category"] as? String ?? state.files[index].kind
            state.files[index].tags = Self.slugs(of: fields["tags"], in: &state)
            return .json(Self.text(["data": row(state.files[index])]))
        }
    }

    /// Changes the tags of files or deletes them. A file that is gone is refused.
    private func changeSeveral(_ action: String, _ fields: [String: Any]) -> String {
        let ids = fields["ids"] as? [String] ?? []
        let patch = (fields["patch"] as? [String: Any])?["tags"] as? [String: Any]
        return state.withLock { state in
            let there = Set(state.files.map(\.id))
            let (added, removed) = (Self.slugs(of: patch?["add"], in: &state), patch?["remove"] as? [String] ?? [])
            for index in state.files.indices where ids.contains(state.files[index].id) && action == "bulk-update" {
                let kept = state.files[index].tags.filter { !removed.contains($0) && !added.contains($0) }
                state.files[index].tags = kept + added
            }
            if action == "bulk-delete" { state.files.removeAll { ids.contains($0.id) } }
            let failed = ids.filter { !there.contains($0) }.map { ["id": $0, "error": "gone", "code": "not_found"] }
            let result: [String: Any] = ["succeeded": ids.filter(there.contains), "failed": failed]
            return Self.text(["data": ["attributes": result]])
        }
    }

    /// Makes a tag of each text that is none.
    private static func slugs(of texts: Any?, in state: inout State) -> [String] {
        (texts as? [String] ?? []).map { text in
            let slug = text.lowercased().replacing(" ", with: "-")
            if state.tags[slug] == nil { state.tags[slug] = text }
            return slug
        }
    }
}

extension Reply {
    /// The same answer with other words in its JSON.
    func replacing(_ words: [String: String]) -> Reply {
        guard case .bytes(let data)? = parts.first, let text = String(bytes: data, encoding: .utf8),
            let body = text.firstRange(of: "\r\n\r\n")?.upperBound
        else { return self }
        let head = text[..<body].split(separator: "\r\n").dropFirst().filter { !$0.hasPrefix("Content-Length") }
        let status = Int(text.split(separator: " ")[1]) ?? 200
        let new = words.reduce(String(text[body...])) { $0.replacing($1.key, with: $1.value) }
        return .whole(status, Data(new.utf8), headers: head.map(String.init))
    }
}
