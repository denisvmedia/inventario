/// What an admin can change about an inventory in its form.
public struct InventoryDetails: Sendable, Equatable {
    let name: String
    let description: String
    let icon: String

    /// Nil when the name is blank. `icon` is one of `NewInventory.icons`, the one that the inventory has, or blank.
    public init?(name: String, description: String, icon: String) {
        guard !name.isBlank else { return nil }
        self.name = name.trimmed
        self.description = description.trimmed
        self.icon = icon
    }

    /// The server empties a field that is missing.
    var body: JSONValue {
        let attributes: JSONObject = [
            "name": .text(name), "description": .text(description), "icon": .text(icon)
        ]
        return ["data": ["type": "groups", "attributes": .object(attributes)]]
    }
}

extension Inventory {
    /// The answer to a change of `old`. It does not tell the role of the account.
    init(_ row: JSONValue, after old: Inventory) throws(Failure) {
        let new = try Inventory(row)
        self.init(
            id: new.id, slug: new.slug, name: new.name, icon: new.icon, description: new.description,
            currency: new.currency, role: new.role ?? old.role, hiddenSections: new.hiddenSections,
            isMigrating: new.isMigrating
        )
    }
}

extension Inventory {
    /// Whether `text` is the name, typed again. The keyboard of iOS writes other quotes and dashes than a browser and
    /// leaves a space after a suggestion, so these differences do not count.
    public func hasName(_ text: String) -> Bool { text.typed == name.typed }
}

extension String {
    /// The text with the characters of a simple keyboard.
    fileprivate var typed: String {
        let plain = [
            "‘": "'", "’": "'", "‚": "'", "“": "\"", "”": "\"", "„": "\"", "«": "\"", "»": "\"", "–": "-", "—": "--",
            "…": "...", "\u{A0}": " "
        ]
        return trimmed.map { plain[String($0)] ?? String($0) }.joined()
    }
}

extension Connection {
    public func save(_ details: InventoryDetails, of inventory: Inventory) async throws -> Inventory {
        let answer = try await api(InventorySettings.update, inventory.id, body: details.body)
        return try Inventory(answer["data"], after: inventory)
    }

    /// Hides these sections for all members, and shows the others.
    public func hide(_ sections: Set<InventorySection>, of inventory: Inventory) async throws -> Inventory {
        let names = InventorySection.allCases.filter(sections.contains).map(\.rawValue)
        let answer = try await api(
            InventorySettings.hideSections, inventory.id,
            body: ["data": ["type": "groups", "attributes": ["hidden_sections": JSONValue(names)]]]
        )
        return try Inventory(answer["data"], after: inventory)
    }

    public func leave(_ inventory: Inventory) async throws {
        do {
            _ = try await api(InventorySettings.leave, inventory.id)
        } catch Failure.missing {
            // Somebody has removed the person already.
        }
    }

    /// Deletes the inventory for all its members. The server compares the name, so it has to be the present one.
    public func delete(_ inventory: Inventory, password: Secret) async throws {
        do {
            _ = try await api(
                InventorySettings.delete, inventory.id,
                body: ["confirm_word": .text(inventory.name), "password": .text(password.value)]
            )
        } catch Failure.invalidFields {
            // The server does not say in a code which of the two is wrong. It is the password, unless somebody has
            // renamed the inventory in the meantime.
            let present = try? await inventories().first { $0.id == inventory.id }
            throw present.map { $0.name == inventory.name } ?? true ? Failure.wrongPassword : .invalidFields
        } catch Failure.missing, Failure.inventoryDeleted {
            // Somebody else has deleted it already.
        }
    }
}
