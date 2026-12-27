import CryptoKit
import Foundation
import Synchronization

/// The files that a test sends to `StubInventario`, and those that it can attach there.
final class StubFiles: Sendable {
    private struct File {
        let id: String
        let name: String
        let type: String
        var sum = ""
        /// The items and areas that have it.
        var items: Set<String> = []
        var group = "images"
        let added = Date()
    }

    private let files = Mutex<[File]>([
        File(id: "71", name: "Invoice of the shop.pdf", type: "application/pdf"),
        File(id: "72", name: "Bicycle in the garden", type: "image/jpeg"),
        File(id: "73", name: "Service book of the bicycle, all pages in one file.pdf", type: "application/pdf"),
        File(id: "14", name: "Frame number", type: "image/jpeg", items: ["2"])
    ])

    /// The names of the files that were attached to an item or an area, in this order.
    func names(of item: String) -> [String] {
        files.withLock { $0.filter { $0.items.contains(item) }.map(\.name) }
    }

    /// A draft has become an item, which has its files from now on.
    func move(from draft: String, to item: String) {
        files.withLock { files in
            for index in files.indices where files[index].items.remove(draft) != nil { files[index].items.insert(item) }
        }
    }

    /// Nil for a request that is not about files. `path` has no query.
    func answer(_ request: StubServer.Request, _ path: String) -> Reply? {
        let parts = path.split(separator: "/").map(String.init)
        guard parts.starts(with: ["api", "v1", "g", "home"]) else { return nil }
        let query = URLComponents(string: request.target)?.queryItems ?? []
        func value(_ name: String) -> String? { query.first { $0.name == name }?.value }
        switch (request.method, parts.dropFirst(4).joined(separator: "/")) {
        case ("POST", "uploads/file"): return .status(201, row(take(request.body)))
        case ("POST", _) where parts.last == "links": return .status(201, attach(parts[5], request.body))
        case ("GET", "files"):
            if let item = value("linked_entity_id") {
                let more = files.withLock { $0.filter { $0.items.contains(item) && $0.id != "14" } }.map(row)
                return .json(StubItemPage.files(of: item, more: more))
            }
            let search = value("search") ?? ""
            let found = files.withLock { $0.filter { search.isEmpty || $0.name.localizedStandardContains(search) } }
            return .json(list(found))
        case ("DELETE", _) where parts.count == 8 && parts[6] == "links": return .status(detach(parts[7]) ? 204 : 404)
        default: return nil
        }
    }

    private func list(_ files: [File]) -> String {
        "{\"data\": [\(files.map(row).joined(separator: ","))], \"meta\": {\"total\": \(files.count)}}"
    }

    /// Takes the only part of the form.
    private func take(_ form: Data) -> File {
        let head = form.firstRange(of: Data("\r\n\r\n".utf8)) ?? form.startIndex..<form.startIndex
        let text = String(bytes: form[..<head.lowerBound], encoding: .utf8) ?? ""
        let end = form.range(of: Data("\r\n--".utf8), options: .backwards)?.lowerBound ?? form.endIndex
        let content = form[head.upperBound..<max(end, head.upperBound)]
        let name = text.components(separatedBy: "filename=\"").last?.components(separatedBy: "\"").first ?? ""
        let type = text.components(separatedBy: "Content-Type: ").last?.components(separatedBy: "\r\n").first ?? ""
        let sum = SHA256.hash(data: content).map { String(format: "%02x", $0) }.joined()
        return files.withLock { files in
            let file = File(id: String(100 + files.count), name: name, type: type, sum: sum)
            files.insert(file, at: 0)
            return file
        }
    }

    private func attach(_ id: String, _ body: Data) -> String {
        let data = (try? JSONSerialization.jsonObject(with: body)) as? [String: [String: Any]]
        let link = data?["data"]?["attributes"] as? [String: String] ?? [:]
        files.withLock { files in
            guard let index = files.firstIndex(where: { $0.id == id }) else { return }
            files[index].items.insert(link["entity_id"] ?? "")
            files[index].group = link["meta"] ?? ""
        }
        return "{}"
    }

    /// False for a link that this server has not made.
    private func detach(_ link: String) -> Bool {
        files.withLock { files in
            for index in files.indices {
                for item in files[index].items where link == "\(files[index].id)-\(item)" {
                    files[index].items.remove(item)
                    return true
                }
            }
            return false
        }
    }

    private func row(_ file: File) -> String {
        // The id of an item is a number, or begins with "item-" when a test has added it. The one of an area is a word.
        let links = file.items.map { item in
            let isItem = Int(item) != nil || item.hasPrefix("item-")
            return ["id": "\(file.id)-\(item)", "entity_type": isItem ? "commodity" : "area", "entity_id": item]
        }
        let attributes: [String: Any] = [
            "title": file.name, "mime_type": file.type, "category": file.group, "size_bytes": 182_133,
            "sha256": file.sum, "links": links, "created_at": file.added.formatted(.iso8601)
        ]
        let row = ["id": file.id, "type": "files", "attributes": attributes] as [String: Any]
        let data = (try? JSONSerialization.data(withJSONObject: row)) ?? Data()
        return String(bytes: data, encoding: .utf8) ?? "{}"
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
