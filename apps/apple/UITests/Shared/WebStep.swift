import Foundation

/// The steps of a test that happen on the web, between two steps in the app. Those of a scenario do what `act` of
/// apps/parity/tools/oracle.py does. It has calls of its own, because the transport of the app is a part of what the
/// tests check.
struct WebStep {
    private typealias Seed = ScenarioTestCase.Seed

    private struct Refused: Error, CustomStringConvertible {
        let description: String
    }

    private let server: String
    // swiftlint:disable:next url_session_outside_transport
    private let session: URLSession
    private var headers: [String: String] = [
        // The oracle tells the sign-ins of an app from those of the web by this name.
        "User-Agent": "inventario-oracle", "Content-Type": "application/json"
    ]

    private init(_ server: String, office: Bool = false) async throws {
        self.server = server
        // swiftlint:disable:next url_session_outside_transport
        session = URLSession(configuration: .ephemeral)
        let email = office ? "operator@backoffice.test" : Seed.owner
        let path = office ? "/backoffice/auth/login" : "/auth/login"
        let answer = try await send("POST", path, ["email": email, "password": Seed.password])
        headers["Authorization"] = "Bearer \(answer["access_token"] as? String ?? "")"
        headers["X-CSRF-Token"] = answer["csrf_token"] as? String
    }

    /// The seeded organization initially chooses recognition for every inventory. Only the local test
    /// server with its empty provider list is suitable for exercising the other policy.
    static func allowInventoryProviders(_ enabled: Bool, on server: String) async throws {
        guard server.hasPrefix("http://127.0.0.1:"), UInt16(server.dropFirst("http://127.0.0.1:".count)) != nil
        else { throw Refused(description: "The test needs the loopback smoke server") }
        let office = try await WebStep(server, office: true)
        let tenants = try await office.rows("/admin/tenants?sort=name")
        guard let tenant = tenants.first(where: { $0["slug"] as? String == "test-org" }),
              let id = tenant["id"] as? String else { throw Refused(description: "Missing test organization") }
        let path = "/admin/tenants/\(id)/ai-vision"
        let answer = try await office.send("GET", path)
        guard let settings = answer["data"] as? [String: Any], let revision = settings["revision"] as? Int,
              settings["mode"] as? String == "inherit", (settings["providers"] as? [Any] ?? []).isEmpty
        else { throw Refused(description: "Expected the seeded recognition settings") }
        if settings["groups_allowed"] as? Bool == enabled { return }
        _ = try await office.send("PUT", path, [
            "mode": "inherit", "revision": revision, "providers": [], "groups_allowed": enabled
        ])
    }

    /// What a step on the web has changed.
    struct Change {
        /// The names of the item, of its area and of its photo.
        let item: String
        let area: String
        let photo: String
    }

    /// The items that S04 adds have this in their names. The oracle looks for it, too.
    static let drill = "smoke drill"

    /// Moves an item to the first area and gives its photo another title. It is the item that S04 has added last, or a
    /// seeded one when that test did not run.
    static func s05(_ server: String) async throws -> Change {
        let web = try await WebStep(server)
        let place = try await web.inventory().place
        let area = try first(try await web.rows("\(place)/areas"))
        let shown = try await web.itemWithPhoto(in: place)
        let name = attributes(shown.row)["name"] as? String ?? ""
        let item = "\(place)/commodities/\(shown.id)"
        let found = try await web.send("GET", item)["data"] as? [String: Any] ?? [:]
        var fields = attributes(found)
        fields["area_id"] = area.id
        _ = try await web.send(
            "PUT", item, ["data": ["id": shown.id, "type": "commodities", "attributes": fields]]
        )

        let photo = try first(try await web.photos(of: shown.id, in: place))
        let title = "\(name) attachment"
        var new: [String: Any] = ["title": title]
        for name in ["description", "tags", "category"] { new[name] = file(photo.row)[name] }
        _ = try await web.send(
            "PUT", "\(place)/files/\(photo.id)", ["data": ["id": photo.id, "type": "files", "attributes": new]]
        )
        return Change(item: name, area: attributes(area.row)["name"] as? String ?? "", photo: title)
    }

    /// The name of the item of `s05`.
    static func shownItem(on server: String) async throws -> String {
        let web = try await WebStep(server)
        return attributes(try await web.itemWithPhoto(in: try await web.inventory().place).row)["name"] as? String ?? ""
    }

    private func photos(of item: String, in place: String) async throws -> [[String: Any]] {
        try await rows("\(place)/files?linked_entity_type=commodity&linked_entity_id=\(item)")
            .filter { (Self.file($0)["mime_type"] as? String)?.hasPrefix("image/") == true }
    }

    private func itemWithPhoto(in place: String) async throws -> (id: String, row: [String: Any]) {
        let search = Self.drill.replacing(" ", with: "%20")
        func number(_ row: [String: Any]) -> Int { Self.attributes(row)["asset_number"] as? Int ?? 0 }
        for row in try await rows("\(place)/commodities?q=\(search)").sorted(by: { number($0) > number($1) }) {
            let id = row["id"] as? String ?? ""
            if try await !photos(of: id, in: place).isEmpty { return (id, row) }
        }
        return try await item("Bicycle", in: place)
    }

    /// The slug of the inventory of the owner and the id of its Bicycle.
    static func s13(_ server: String) async throws -> (slug: String, bicycle: String) {
        let web = try await WebStep(server)
        let place = try await web.inventory().place
        return (String(place.dropFirst(3)), try await web.item("Bicycle", in: place).id)
    }

    /// Makes the teammate a viewer of the inventory of the owner. Returns its name.
    static func s06(_ server: String) async throws -> String {
        let web = try await WebStep(server)
        let inventory = try await web.inventory()
        let members = "/groups/\(inventory.id)/members"
        let member = try first(
            try await web.rows(members).filter {
                (attributes($0)["user"] as? [String: Any])?["email"] as? String == Seed.teammate
            }
        )
        _ = try await web.send(
            "PATCH", "\(members)/\(attributes(member.row)["member_user_id"] as? String ?? "")",
            ["data": ["type": "group_memberships", "attributes": ["role": "viewer"]]]
        )
        return inventory.name
    }

    /// Writes something into every field of an item that a person can fill, and takes it back into use. Returns what
    /// the server has then, as JSON by the name of the field.
    static func fill(_ name: String, on server: String) async throws -> [String: String] {
        let web = try await WebStep(server)
        let place = try await web.inventory().place
        let item = try await web.item(name, in: place)
        var fields = attributes(item.row)
        fields.merge([
            "status": "in_use", "status_date": NSNull(), "status_note": "", "sale_price": NSNull(),
            "brand": "Northwind", "model": "S1", "serial_number": "S-1", "extra_serial_numbers": ["S-2"],
            "part_numbers": ["P-1"], "urls": ["https://shop.example/a?b=1"], "comments": "Two\nlines",
            "warranty_expires_at": "2030-01-31", "warranty_notes": "The card is in the box",
            "custom_fields": [try await web.customField(in: place): 12.5]
        ]) { $1 }
        _ = try await web.send(
            "PUT", "\(place)/commodities/\(item.id)",
            ["data": ["id": item.id, "type": "commodities", "attributes": fields]]
        )
        return try await record(name, on: server)
    }

    /// What the server has about an item, as JSON by the name of the field.
    static func record(_ name: String, on server: String) async throws -> [String: String] {
        let web = try await WebStep(server)
        let place = try await web.inventory().place
        let found = try await web.send("GET", "\(place)/commodities/\(try await web.item(name, in: place).id)")
        return try attributes(found["data"] as? [String: Any] ?? [:]).mapValues {
            try text(try JSONSerialization.data(withJSONObject: [$0], options: .sortedKeys))
        }
    }

    private func item(_ name: String, in place: String) async throws -> (id: String, row: [String: Any]) {
        try Self.first(
            try await rows("\(place)/commodities?q=\(name)").filter { Self.attributes($0)["name"] as? String == name }
        )
    }

    /// The id of a field for a number, a new one or that of an earlier try.
    private func customField(in place: String) async throws -> String {
        let name = "Length"
        let old = try await rows("\(place)/custom-fields").first { Self.attributes($0)["name"] as? String == name }
        let body = ["data": ["type": "custom_fields", "attributes": ["name": name, "type": "number"]]]
        let field = if let old { old } else {
            try await send("POST", "\(place)/custom-fields", body)["data"] as? [String: Any] ?? [:]
        }
        return field["id"] as? String ?? ""
    }

    /// S09 uses the names of the two seeded inventories as the picker does.
    static func s09(_ server: String) async throws -> (own: String, other: String) {
        let web = try await WebStep(server)
        let groups = try await web.rows("/groups").map(attributes)
        func name(_ role: String) throws -> String {
            guard let group = groups.first(where: { $0["current_user_role"] as? String == role }),
                  let name = group["name"] as? String, !name.isEmpty else {
                throw Refused(description: "No seeded inventory with role \(role)")
            }
            return name
        }
        return try (name("owner"), name("user"))
    }

    private struct Inventory {
        let id: String
        let name: String
        /// Where its calls begin.
        let place: String
    }

    /// The inventory that the account owns.
    private func inventory() async throws -> Inventory {
        let own = try await rows("/groups").filter { Self.attributes($0)["current_user_role"] as? String == "owner" }
        let fields = Self.attributes(try Self.first(own).row)
        return Inventory(
            id: fields["id"] as? String ?? "", name: fields["name"] as? String ?? "",
            place: "/g/\(fields["slug"] as? String ?? "")"
        )
    }

    private func rows(_ path: String) async throws -> [[String: Any]] {
        try await send("GET", path)["data"] as? [[String: Any]] ?? []
    }

    private func send(_ method: String, _ path: String, _ body: [String: Any]? = nil) async throws -> [String: Any] {
        guard let address = URL(string: "\(server)/api/v1\(path)") else { throw Refused(description: path) }
        // swiftlint:disable:next url_request_outside_transport
        var request = URLRequest(url: address)
        request.httpMethod = method
        request.allHTTPHeaderFields = headers
        request.httpBody = try body.map { try JSONSerialization.data(withJSONObject: $0) }
        let (data, answer) = try await session.data(for: request)
        let status = (answer as? HTTPURLResponse)?.statusCode
        guard let status, 200..<300 ~= status else {
            throw Refused(description: "\(method) \(path) answers \(status.map(String.init) ?? "nothing")")
        }
        return try JSONSerialization.jsonObject(with: data) as? [String: Any] ?? [:]
    }

    private static func first(_ rows: [[String: Any]]) throws -> (id: String, row: [String: Any]) {
        guard let row = rows.first else { throw Refused(description: "The server is not seeded") }
        return (row["id"] as? String ?? "", row)
    }

    private static func text(_ json: Data) throws -> String {
        guard let text = String(bytes: json, encoding: .utf8) else { throw Refused(description: "No text") }
        return text
    }

    private static func attributes(_ row: [String: Any]) -> [String: Any] { row["attributes"] as? [String: Any] ?? [:] }

    /// A file has its fields next to its id.
    private static func file(_ row: [String: Any]) -> [String: Any] { row }
}
