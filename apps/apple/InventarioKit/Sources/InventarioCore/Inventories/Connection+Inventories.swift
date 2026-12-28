import Foundation

extension Connection {
    /// The inventories that the account is a member of.
    public func inventories() async throws -> [Inventory] {
        try await whole(Groups.list, count: "groups", read: Inventory.init)
    }

    /// The id of the inventory that the account has chosen to start with, if there is one.
    public func defaultInventory() async throws -> Inventory.ID? {
        let id = try await api(Profile.read)["default_group_id"].text
        return id.isBlank ? nil : id
    }

    /// Creates an inventory that belongs to the account.
    public func create(_ inventory: NewInventory) async throws -> Inventory {
        let attributes: JSONObject = [
            "name": .text(inventory.name), "group_currency": .text(inventory.currency),
            "description": .text(inventory.description), "icon": .text(inventory.icon),
            "collection_set": .flag(inventory.hasCollectionSet)
        ]
        let answer = try await api(Groups.create, body: ["data": ["type": "groups", "attributes": .object(attributes)]])
        return try Inventory(answer["data"])
    }

    /// What an invitation opens. `token` comes from `Endpoint.invitation`.
    public func invitation(_ token: String) async throws -> Invitation {
        Invitation(try await api(Invitations.read, token))
    }

    /// Makes the account a member of the inventory, whose id it returns.
    public func accept(invitation token: String) async throws -> Inventory.ID {
        try await api(Invitations.accept, token)["data"]["attributes"].needed("group_id")
    }
}

// MARK: - The shared lists

extension Connection {
    public func locations(of inventory: Inventory) async throws -> [Location] {
        try await whole(SharedLists.locations, in: inventory, count: "locations", read: Location.init)
    }

    public func areas(of inventory: Inventory) async throws -> [Area] {
        try await whole(SharedLists.areas, in: inventory, count: "areas", read: Area.init)
    }

    public func itemTypes(of inventory: Inventory) async throws -> [ItemType] {
        try await api(SharedLists.itemTypes, inventory.slug).rows().map(ItemType.init)
    }

    /// The tags of items.
    public func tags(of inventory: Inventory) async throws -> [ItemTag] {
        try await whole(
            SharedLists.tags, in: inventory, query: ["kind": "commodity", "include": "usage"], count: "total",
            read: ItemTag.init
        )
    }

    public func sellers(of inventory: Inventory) async throws -> [Seller] {
        try await api(SharedLists.sellers, inventory.slug).rows().map(Seller.init)
    }

    public func customFields(of inventory: Inventory) async throws -> [CustomField] {
        try await api(SharedLists.customFields, inventory.slug).rows().map(CustomField.init)
    }

    public func savedViews(of inventory: Inventory) async throws -> [SavedView] {
        try await api(SharedLists.savedViews, inventory.slug).rows().map(SavedView.init)
    }

    /// How many entries wait in the inbox.
    public func inboxCount(of inventory: Inventory) async throws -> Int {
        let page = [URLQueryItem(name: "page", value: "1"), URLQueryItem(name: "per_page", value: "1")]
        return try await api(SharedLists.inbox, inventory.slug, query: page)["meta"]["entries"].int ?? 0
    }

    /// Reads a list to its end. `count` names the field with the number of all rows.
    func whole<Row>(
        _ operation: APIOperation, in inventory: Inventory? = nil, query: KeyValuePairs<String, String> = [:],
        count: String, pageSize: Int = PageSize.whole, read: (JSONValue) throws(Failure) -> Row
    ) async throws -> [Row] {
        var rows: [Row] = []
        var page = 1
        while true {
            let query = query.map { URLQueryItem(name: $0, value: $1) } + [
                URLQueryItem(name: "page", value: String(page)),
                URLQueryItem(name: "per_page", value: String(pageSize))
            ]
            let answer = if let inventory {
                try await api(operation, inventory.slug, query: query)
            } else {
                try await api(operation, query: query)
            }
            let new = try answer.rows()
            for row in new { rows.append(try read(row)) }
            guard !new.isEmpty, rows.count < answer["meta"][count].int ?? 0 else { return rows }
            page += 1
        }
    }
}
