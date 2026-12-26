import Foundation

extension Connection {
    /// What is in the locations and areas, by their ids. A place without items is missing.
    public func placeTotals(in inventory: Inventory) async throws -> [String: PlaceTotal] {
        PlaceTotal.all(in: try await api(Places.totals, inventory.slug))
    }

    /// Changes the location with this id, or adds one.
    public func save(_ entry: LocationEntry, as id: Location.ID?, in inventory: Inventory) async throws {
        if let id {
            let body = body(of: "locations", id: id, entry.fields)
            _ = try await api(Places.changeLocation, inventory.slug, id, body: body)
        } else {
            _ = try await api(Places.addLocation, inventory.slug, body: body(of: "locations", entry.fields))
        }
    }

    /// Changes the area with this id, or adds one.
    public func save(_ entry: AreaEntry, as id: Area.ID?, in inventory: Inventory) async throws {
        if let id {
            let body = body(of: "areas", id: id, entry.fields)
            _ = try await api(Places.changeArea, inventory.slug, id, body: body)
        } else {
            _ = try await api(Places.addArea, inventory.slug, body: body(of: "areas", entry.fields))
        }
    }

    private func body(of type: String, id: String? = nil, _ fields: JSONValue) -> JSONValue {
        var data: JSONObject = ["type": .text(type), "attributes": fields]
        if let id { data["id"] = .text(id) }
        return ["data": .object(data)]
    }

    /// Deletes a place, with its areas and the files that are attached to nothing else. Its items stay, without an area.
    public func delete(_ kind: PlaceKind, _ id: String, in inventory: Inventory) async throws {
        let operation = kind == .area ? Places.deleteArea : Places.deleteLocation
        do {
            _ = try await api(
                operation, inventory.slug, id, query: [URLQueryItem(name: "strategy", value: "unlink")]
            )
        } catch Failure.missing {
            // Somebody was faster, or the answer to an earlier try got lost.
        }
    }

    /// One page of the photos and documents of a place. The first page has the number 1.
    public func files(
        of kind: PlaceKind, _ id: String, in inventory: Inventory, page: Int
    ) async throws -> Page<Attachment> {
        try await files(linkedTo: kind.rawValue, id, in: inventory, page: page)
    }

    /// Takes a file away from a place. The file itself stays.
    public func unlink(
        _ file: Attachment, from kind: PlaceKind, _ id: String, in inventory: Inventory
    ) async throws {
        try await remove(file.links(to: kind, id), of: file, in: inventory)
    }
}

extension Attachment {
    /// The attachments to a place.
    public func links(to kind: PlaceKind, _ id: String) -> [Link] {
        links.filter { $0.entityType == kind.rawValue && $0.entityId == id }
    }
}
