import Foundation
import Synchronization

/// The places that a test adds to the inventory "Office", which starts without any.
final class StubPlaces: Sendable {
    private struct Place {
        /// "locations" or "areas".
        let kind: String
        let id: String
        var fields: [String: String]
    }

    private let places = Mutex<[Place]>([])

    /// Nil for a request that is not about them. `path` has no query.
    func answer(_ request: StubServer.Request, _ path: String) -> Reply? {
        let parts = path.split(separator: "/").map(String.init)
        guard parts.starts(with: ["api", "v1", "g", "office"]), let kind = parts.dropFirst(4).first,
            ["locations", "areas"].contains(kind)
        else { return nil }
        let id = parts.count > 5 ? parts[5] : nil
        return switch request.method {
        case "GET": .json(list(kind))
        case "POST": .status(201, add(kind, fields(request.body)))
        case "PUT": change(id, fields(request.body))
        case "DELETE": delete(id)
        default: nil
        }
    }

    private func fields(_ body: Data) -> [String: String] {
        let body = (try? JSONSerialization.jsonObject(with: body)) as? [String: Any]
        return (body?["data"] as? [String: Any])?["attributes"] as? [String: String] ?? [:]
    }

    private func list(_ kind: String) -> String {
        let rows = places.withLock { $0.filter { $0.kind == kind } }
            .map { ["id": $0.id, "attributes": $0.fields] as [String: Any] }
        let data = try? JSONSerialization.data(withJSONObject: ["data": rows, "meta": [kind: rows.count]])
        return data.flatMap { String(bytes: $0, encoding: .utf8) } ?? "{}"
    }

    private func add(_ kind: String, _ fields: [String: String]) -> String {
        places.withLock { $0.append(Place(kind: kind, id: "\(kind)-\($0.count + 1)", fields: fields)) }
        return "{}"
    }

    private func change(_ id: String?, _ fields: [String: String]) -> Reply {
        places.withLock { places in
            guard let index = places.firstIndex(where: { $0.id == id }) else { return .status(404) }
            places[index].fields = fields
            return .json("{}")
        }
    }

    private func delete(_ id: String?) -> Reply {
        places.withLock { $0.removeAll { $0.id == id || $0.fields["location_id"] == id } }
        return .status(204)
    }
}
