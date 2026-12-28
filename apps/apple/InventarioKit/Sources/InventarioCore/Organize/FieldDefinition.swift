import Foundation

extension CustomField {
    public var valueCount: Int { itemCount + trashedItemCount + draftCount }
}

/// The choices and per-type values in the definition of a custom field.
public struct FieldDefinition: Sendable, Equatable {
    public let original: CustomField?
    private let currency: String
    private var newKind: CustomFieldKind = .text
    public struct SavedChoice: Identifiable, Sendable, Equatable {
        public let id: String
        public var label: String
    }

    public var savedChoices: [SavedChoice]
    /// Only additions use free text. A removed choice never lends its ID to a new line.
    public var choices = ""
    public var types: Set<String>
    /// A new field may change kind while the form is open. An amount should never become a date.
    private var defaults: [CustomFieldKind: [String: String]] = [:]

    public init(_ field: CustomField?, currency: String) {
        original = field
        self.currency = currency
        savedChoices = field?.options.map { SavedChoice(id: $0.id, label: $0.label) } ?? []
        types = Set(field?.templates.map(\.itemType) ?? [])
        guard let field, let kind = field.kind else { return }
        for template in field.templates {
            let value = field.value(from: template.defaultValue, currency: currency)
            defaults[kind, default: [:]][template.itemType] = kind == .money ? value["amount"].text : value.text
        }
    }

    public var kind: CustomFieldKind {
        get { original?.kind ?? newKind }
        set { if original == nil { newKind = newValue } }
    }

    public var allowsDefaults: Bool { kind != .itemLink && (kind != .select || original != nil) }

    public subscript(type: String) -> String {
        get { defaults[kind]?[type] ?? "" }
        set { defaults[kind, default: [:]][type] = newValue }
    }

    public var options: [(id: String?, label: String)] {
        let added = choices.split(whereSeparator: \.isNewline).map { String($0).trimmed }.filter { !$0.isEmpty }
        return savedChoices.map { ($0.id, $0.label.trimmed) } + added.map { (nil, $0) }
    }

    public var hasDistinctChoices: Bool {
        var seen = Set<String>()
        return options.allSatisfy { !$0.label.isEmpty && seen.insert($0.label).inserted }
    }

    public mutating func moveChoice(_ id: String, by step: Int) {
        guard let index = savedChoices.firstIndex(where: { $0.id == id }),
              step == 1 || step == -1, savedChoices.indices.contains(index + step) else { return }
        savedChoices.swapAt(index, index + step)
    }

    public var losses: [CustomField.Option] {
        let kept = Set(options.compactMap(\.id))
        return original?.options.filter { $0.itemCount > 0 && !kept.contains($0.id) } ?? []
    }

    public func currency(of type: String) -> String {
        let before = original?.templates.first { $0.itemType == type }?.defaultValue["currency"].text ?? ""
        return before.isBlank ? currency : before
    }

    private func value(of type: String) -> JSONValue {
        let text = self[type]
        // A stored empty string is distinct from a missing default. Renaming a field
        // must also preserve the spaces of a long text, even when they are its only content.
        if kind == .longText, !text.isEmpty { return .text(text) }
        if kind == .text || kind == .longText,
           let stored = original?.templates.first(where: { $0.itemType == type })?.defaultValue,
           stored == .text(text) {
            return stored
        }
        guard allowsDefaults, !text.isBlank else { return .null }
        switch kind {
        case .boolean: return Bool(text).map(JSONValue.flag) ?? .null
        case .select: return options.contains { $0.id == text } ? .text(text) : .null
        default: return kind.sent(text, currency: currency(of: type))
        }
    }

    public func problem(for type: String) -> FieldProblem? {
        let field = original ?? CustomField(
            id: "", name: "", kind: kind, options: [], templates: [], itemCount: 0, trashedItemCount: 0, draftCount: 0
        )
        return field.problem(in: value(of: type))
    }

    func attributes(_ name: String) -> JSONObject {
        var data: JSONObject = ["name": .text(name.trimmed), "type": .text(kind.rawValue)]
        if kind == .select {
            data["options"] = .list(options.map { option in
                var choice: JSONObject = ["label": .text(option.label)]
                if let id = option.id { choice["id"] = .text(id) }
                return .object(choice)
            })
        }
        data["templates"] = .list(types.sorted().map {
            ["item_type_id": .text($0), "default_value": value(of: $0)]
        })
        return data
    }
}
