import Foundation
import Synchronization

/// Changes only the selected items of Home and serves the next list from that state.
final class StubBulk: Sendable {
    private let items = Mutex(StubItems.all)

    func answer(_ request: StubServer.Request, _ path: String) -> Reply? {
        let base = "/api/v1/g/home/commodities"
        if path == base, request.method == "GET" {
            let query = URLComponents(string: request.target)?.queryItems ?? []
            return StubItems.answer("commodities", query, of: items.withLock { $0 }).map { .json($0) }
        }
        guard [base + "/bulk-move", base + "/bulk-move-to-group"].contains(path), request.method == "POST" else {
            return nil
        }
        guard let body = try? JSONSerialization.jsonObject(with: request.body) as? [String: Any],
            let data = body["data"] as? [String: Any], let fields = data["attributes"] as? [String: Any],
            let ids = fields["ids"] as? [String]
        else { return .status(400) }
        let movingOut = path.hasSuffix("bulk-move-to-group")
        if movingOut {
            guard fields["target_group"] as? String == "office", fields["expected_currency"] as? String == "EUR",
                fields["area_id"] is NSNull else { return .status(400) }
        }
        // While the picker was open, somebody lent out the bicycle.
        let moved = ids.filter { !movingOut || $0 != "2" }
        let failed = moved.count < ids.count ? #"{"id":"2","code":"lent_out"}"# : ""
        items.withLock { rows in
            if movingOut {
                rows.removeAll { moved.contains(String($0.id)) }
            } else {
                for index in rows.indices where moved.contains(String(rows[index].id)) {
                    rows[index].area = fields["area_id"] as? String
                }
            }
        }
        let succeeded = moved.map { "\"\($0)\"" }.joined(separator: ",")
        return .json(#"{"data":{"attributes":{"succeeded":[\#(succeeded)],"failed":[\#(failed)]}}}"#)
    }
}
