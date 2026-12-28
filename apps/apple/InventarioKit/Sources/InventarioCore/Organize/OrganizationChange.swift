import Foundation

/// One change to a list in Settings. The form and the swipe on the list use the same deletion.
public struct OrganizationChange: Sendable {
    let operation: APIOperation
    let id: String?
    let body: JSONValue?
    let query: [URLQueryItem]

    private init(
        _ resource: String, _ id: String?, _ create: APIOperation, _ edit: APIOperation, _ attributes: JSONObject
    ) {
        self.id = id
        operation = id == nil ? create : edit
        var data: JSONObject = ["type": .text(resource), "attributes": .object(attributes)]
        if let id { data["id"] = .text(id) }
        body = ["data": .object(data)]
        query = []
    }

    private init(_ delete: APIOperation, _ id: String, _ query: [URLQueryItem] = []) {
        operation = delete
        self.id = id
        body = nil
        self.query = query
    }

    public static func tag(_ tag: ItemTag?, forFiles: Bool, label: String, color: TagColor) -> Self {
        var fields: JSONObject = ["label": .text(label.trimmed), "color": .text(color.rawValue)]
        if tag == nil {
            fields["kind"] = forFiles ? "file" : "commodity"
            fields["slug"] = .text(tagSlug(label))
        }
        return Self("tags", tag?.id, Organize.addTag, Organize.editTag, fields)
    }

    /// Match NormalizeTagSlug on the server. Keep combining marks only inside a word.
    static func tagSlug(_ label: String) -> String {
        // Swift's basic lowercased() misses the final sigma. Use the same root locale as the server.
        let lower = label.precomposedStringWithCanonicalMapping
            .lowercased(with: Locale(identifier: "und")).precomposedStringWithCanonicalMapping
        var slug = String.UnicodeScalarView()
        var inWord = false
        for scalar in lower.unicodeScalars {
            switch scalar.properties.generalCategory {
            case .uppercaseLetter, .lowercaseLetter, .titlecaseLetter, .modifierLetter, .otherLetter,
                 .decimalNumber, .letterNumber, .otherNumber:
                if !inWord && !slug.isEmpty { slug.append("-") }
                slug.append(scalar)
                inWord = true
            case .spacingMark, .nonspacingMark, .enclosingMark:
                if inWord { slug.append(scalar) }
            default:
                inWord = false
            }
        }
        return String(slug)
    }

    public static func delete(_ tag: ItemTag) -> Self {
        Self(Organize.deleteTag, tag.id, [URLQueryItem(name: "force", value: "true")])
    }

    public static func seller(_ seller: Seller?, name: String, website: String, contact: String, note: String) -> Self {
        Self("sellers", seller?.id, Sellers.create, Organize.editSeller, [
            "name": .text(name.trimmed), "website": .text(website.trimmed),
            "contact": .text(contact.trimmed), "note": .text(note.trimmed)
        ])
    }

    public static func delete(_ seller: Seller) -> Self { Self(Organize.deleteSeller, seller.id) }

    /// The translated name of a built-in type must not become its permanent name when only its icon changed.
    public static func type(_ type: ItemType?, shownAs label: String, name: String, icon: String) -> Self {
        var fields: JSONObject = [:]
        if type?.icon != icon { fields["icon"] = .text(icon) }
        if type == nil || name.trimmed != label { fields["name"] = .text(name.trimmed) }
        return Self("item_types", type?.id, Organize.addType, Organize.editType, fields)
    }

    public static func delete(_ type: ItemType, movingTo other: ItemType? = nil) -> Self {
        Self(Organize.deleteType, type.id, other.map { [URLQueryItem(name: "reassign_to", value: $0.id)] } ?? [])
    }

    public static func field(_ draft: FieldDefinition, name: String) -> Self {
        Self("custom_fields", draft.original?.id, Organize.addField, Organize.editField, draft.attributes(name))
    }

    public static func delete(_ field: CustomField) -> Self {
        Self(Organize.deleteField, field.id, [
            URLQueryItem(name: "delete_values", value: "true"),
            URLQueryItem(name: "expected_values", value: String(field.valueCount))
        ])
    }

    public static func view(_ view: SavedView?, name: String, shared: Bool, query: String) -> Self {
        var fields: JSONObject = ["name": .text(name.trimmed), "shared": .flag(shared)]
        if view == nil {
            fields["query"] = .text(query)
            fields["show_in_sidebar"] = true
        }
        return Self("saved_views", view?.id, Organize.addView, Organize.editView, fields)
    }

    public static func delete(_ view: SavedView) -> Self { Self(Organize.deleteView, view.id) }
}

extension Connection {
    public func organize(_ change: OrganizationChange, in inventory: Inventory) async throws {
        if let id = change.id {
            _ = try await api(change.operation, inventory.slug, id, query: change.query, body: change.body)
        } else {
            _ = try await api(change.operation, inventory.slug, body: change.body)
        }
    }

    public func tags(forFiles: Bool, in inventory: Inventory) async throws -> [ItemTag] {
        try await whole(
            SharedLists.tags, in: inventory, query: ["kind": forFiles ? "file" : "commodity", "include": "usage"],
            count: "total", pageSize: PageSize.records, read: ItemTag.init
        )
    }
}
