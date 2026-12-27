import Foundation

/// A form for an item, with everything that it needs to go on after a restart.
///
/// Two keys go with a new item. The server makes one draft for the first one and one item for the second one, however
/// often it gets them. So they are on the device before the first request, and a request whose answer got lost can be
/// repeated.
public struct ItemForm: Sendable, Equatable, Codable {
    /// What the form was opened for.
    public enum Subject: Sendable, Hashable, Codable {
        /// The id is that of the form.
        case new(UUID)
        case item(Item.ID)
        case draft(ItemDraft.ID)
    }

    /// The item on the server.
    struct Saved: Sendable, Equatable, Codable {
        let id: Item.ID
        /// The one that the next change is based on.
        var revision: Int?
    }

    public let subject: Subject
    public var values: FormValues { didSet { if values != oldValue { areValuesSaved = false } } }
    /// What the server has, or what a new item starts with. `values` differ from it by what the person has changed.
    var base: FormValues
    /// Whether the server knows what the price of `base` is in the currency of the inventory.
    private(set) var isConverted = false
    public var files: [FormFile] = []
    /// The type whose values the custom fields have got.
    var filledFor: String?
    /// What was found on the photos. Nil while nobody has asked the server for it.
    public var recognized: RecognizedPhotos?
    /// The fields that the person has changed, so that no suggestion takes their place.
    var written: Set<FormField>?

    var draftKey = UUID().uuidString
    var itemKey = UUID().uuidString
    var draft: ItemDraft?
    /// Nil until the item is there.
    var item: Saved?
    /// Whether the item can be there although the server has not said so. Only the same request again tells.
    public internal(set) var isPromoting = false
    /// Whether the server has the values, so that only files can be missing.
    public internal(set) var areValuesSaved = false

    /// The form for a new item.
    public init(new id: UUID, area: Area.ID? = nil, currency: String) {
        subject = .new(id)
        values = FormValues()
        values.area = area ?? ""
        values.currency = currency
        base = values
    }

    /// `answer` is the one about a single item.
    init(item answer: JSONValue, currency: String) throws(Failure) {
        let row = answer["data"]
        guard case .object(let record) = row["attributes"] else { throw .unexpected }
        let id = try row.needed("id")
        subject = .item(id)
        item = Saved(id: id, revision: record["revision"]?.int)
        values = FormValues(record, currency: currency)
        base = values
        filledFor = values.type
        isConverted = Self.isConverted(record)
    }

    init(draft: ItemDraft, currency: String) {
        subject = .draft(draft.id)
        self.draft = draft
        values = FormValues(draft.values, currency: currency, isDraft: true)
        base = values
        filledFor = values.type
        isConverted = Self.isConverted(draft.values)
    }

    private static func isConverted(_ record: JSONObject) -> Bool {
        record["converted_original_price"]?.text.isBlank == false
    }

    public var isNew: Bool { if case .new = subject { true } else { false } }
    /// Whether the server has no item yet, so that the form can still become a draft.
    public var isUnsaved: Bool { item == nil && !isPromoting }
    /// Whether the person would lose something without the form.
    public var isEdited: Bool { values != base || !files.isEmpty || isPromoting }
    /// Whether the item is saved and only files are missing.
    public var waitsForFiles: Bool { areValuesSaved && !files.isEmpty }

    var keepsConversion: Bool { values.price == base.price && values.currency == base.currency }

    /// The item is there with the values of this form. `record` is what the server has now.
    mutating func saved(as id: Item.ID, _ record: JSONObject) {
        item = Saved(id: id, revision: record["revision"]?.int)
        isPromoting = false
        areValuesSaved = true
        base = values
        isConverted = Self.isConverted(record)
    }

    /// Goes on from what somebody else has saved, with the changes of the person on top. Returns the fields that both
    /// have changed, or nil when the server has everything of this form already.
    mutating func rebase(on record: JSONObject, isDraft: Bool, in context: FormContext) -> [FormField]? {
        let theirs = FormValues(record, currency: context.currency, isDraft: isDraft)
        let (merged, both) = values.merged(into: theirs, since: base, in: context)
        let isDone = merged.isSame(as: theirs, in: context)
        (values, base) = (merged, theirs)
        isConverted = Self.isConverted(record)
        areValuesSaved = isDone && !isDraft
        return isDone ? nil : both
    }

    /// Forgets the draft and its keys. Somebody has deleted it, so nothing was made with them.
    mutating func startOver() {
        draft = nil
        (draftKey, itemKey) = (UUID().uuidString, UUID().uuidString)
        isPromoting = false
    }

    // MARK: - The type and its values

    /// Chooses a type for a new item, and gives the custom fields the values that the type starts with. An item or a
    /// draft that was opened keeps what it has until its type changes.
    public mutating func fill(in context: FormContext) {
        guard !isPromoting, !areValuesSaved else { return }
        if isNew, item == nil, !context.types.contains(where: { $0.slug == values.type }) {
            let usual = (context.types.first { $0.slug == "other" } ?? context.types.first)?.slug ?? ""
            // The person has not chosen it.
            if base.type == values.type { base.type = usual }
            values.type = usual
        }
        guard filledFor != values.type, !context.fields.isEmpty,
            let type = context.types.first(where: { $0.slug == values.type })
        else { return }
        filledFor = values.type
        let old = values.customValues(in: context)
        for (id, value) in CustomField.defaults(context.fields, for: type.id, in: old) {
            if base.type == values.type { base.custom[id] = .value(value) }
            values.custom[id] = .value(value)
        }
    }

    /// The fields of the inventory that the form shows, in their order. One with a typed value is there also while the
    /// list is missing.
    public func fields(in context: FormContext) -> [CustomField] {
        let type = context.types.first { $0.slug == values.type }
        let known = context.fields.filter { field in
            let entry = values.custom[field.id]
            // A field does not go away while the person clears it.
            return entry?.kind != nil || !(base.custom[field.id]?.isEmpty(in: field, context) ?? true)
                || field.isShown(for: type, with: entry?.sent(of: field, currency: context.currency) ?? .null)
        }
        let typed = values.custom.sorted { $0.key < $1.key }.compactMap { id, entry in
            context.field(id) == nil ? entry.kind.map { CustomField(id, $0) } : nil
        }
        return known + typed
    }

    /// Whether a value belongs to a field that the app does not know, so that the list of the fields is too old.
    public func hasUnknownField(in context: FormContext) -> Bool {
        values.custom.contains { id, entry in
            guard let field = context.field(id) else { return entry != .value(.null) }
            return field.kind == .select && field.problem(in: entry.sent(of: field, currency: "")) != nil
        }
    }
}

extension CustomEntry {
    fileprivate func isEmpty(in field: CustomField, _ context: FormContext) -> Bool {
        sent(of: field, currency: context.currency).isNull
    }
}

extension CustomField {
    /// Stands in for one whose list is missing.
    fileprivate init(_ id: String, _ kind: CustomFieldKind) {
        self.init(
            id: id, name: "", kind: kind, options: [], templates: [], itemCount: 0, trashedItemCount: 0, draftCount: 0
        )
    }
}

// MARK: - What is still wrong

extension ItemForm {
    /// The first field that stops the item from being saved.
    public func firstProblem(in context: FormContext) -> FormField? {
        let own = fields(in: context).flatMap { field in
            [FormField.custom(field.id)] + (field.kind == .money ? [.customCurrency(field.id)] : [])
        }
        let order = [.name, .type, .quantity] + own + [.price, .currency, .value, .webLinks]
        return order.first { problem(of: $0, in: context) != nil }
    }

    public func problem(of field: FormField, in context: FormContext) -> FormProblem? {
        switch field {
        case .name: values.name.isBlank ? .name : nil
        case .type: isUnsaved && !context.types.contains { $0.slug == values.type } ? .type : nil
        case .quantity: values.count == nil ? .quantity : nil
        case .custom(let id): problem(ofCustom: id, in: context).flatMap { $0 == .shortCurrency ? nil : $0 }
            .map { .value($0, limits: kind(of: id, in: context)?.limits ?? []) }
        case .customCurrency(let id):
            problem(ofCustom: id, in: context) == .shortCurrency ? .value(.shortCurrency) : nil
        case .price: Self.problem(inAmount: values.price, isDrafted: values.isPriceDrafted)
        case .currency: values.price.isBlank || values.currency.count == 3 ? nil : .value(.shortCurrency)
        case .value:
            Self.problem(inAmount: values.value, isDrafted: values.isValueDrafted)
                ?? (needsValue(in: context) ? .valueNeeded : nil)
        case .webLinks: values.webLinks.entries.allSatisfy(\.isWebAddress) ? nil : .value(.webAddress)
        case .area, .brand, .model, .serial, .notes, .tags, .purchased, .seller, .warranty, .warrantyNotes,
            .shortName, .moreSerials, .partNumbers: nil
        }
    }

    /// Whether typing on can still make the text of this field fit. Until then nothing is said about it.
    public func canBecomeValid(_ field: FormField, in context: FormContext) -> Bool {
        switch field {
        case .custom(let id):
            guard let field = fields(in: context).first(where: { $0.id == id }) else { return true }
            return field.canBecomeValid(values.typed(id))
        case .price: return values.price.canBecome { Amount($0, isDrafted: values.isPriceDrafted) != nil }
        case .value: return values.value.canBecome { Amount($0, isDrafted: values.isValueDrafted) != nil }
        case .webLinks:
            return values.webLinks.entries.allSatisfy { $0.isWebAddress || $0.canBecome(\.isWebAddress) }
        default: return true
        }
    }

    /// The database has as much room for these as for the amounts of custom fields. The server rounds the decimals.
    static func problem(inAmount text: String, isDrafted: Bool) -> FormProblem? {
        guard !text.isBlank else { return nil }
        guard let amount = Amount(text, isDrafted: isDrafted), let number = PlainDecimal(amount.sent) else {
            return .value(.amount)
        }
        let limits = CustomFieldKind.money.limits
        return number.whole.count > limits[0] ? .value(.digits, limits: limits) : nil
    }

    /// The server wants to know the worth of an item in the currency of the inventory. The conversion that it has for
    /// an unchanged price is enough. So is nothing for an item that has had nothing.
    private func needsValue(in context: FormContext) -> Bool {
        guard !values.price.isBlank, values.currency != context.currency, values.value.isBlank else { return false }
        return !(keepsConversion && (isConverted || item != nil && base.value.isBlank))
    }

    private func kind(of id: CustomField.ID, in context: FormContext) -> CustomFieldKind? {
        context.field(id)?.kind ?? values.custom[id]?.kind
    }

    private func problem(ofCustom id: CustomField.ID, in context: FormContext) -> FieldProblem? {
        guard let entry = values.custom[id], let kind = kind(of: id, in: context) else { return nil }
        let value = entry.sent(of: context.field(id), currency: context.currency)
        return (context.field(id) ?? CustomField(id, kind)).problem(in: value)
    }
}

extension FormValues {
    /// The text in the field of a custom field, the way it was typed.
    public func typed(_ id: CustomField.ID) -> String {
        switch custom[id] {
        case .number(let text), .money(let text, _, _): text
        case .value(.object(let amount)): (amount["amount"] ?? amount["value"])?.text ?? ""
        case .value(let value): value.text
        case nil: ""
        }
    }

    /// The currency in the field of an amount. Nil when nobody has chosen one.
    public func currency(ofCustom id: CustomField.ID) -> String? {
        switch custom[id] {
        case .money(_, let currency, _): currency
        // The web form writes "value", and names no currency until somebody chooses one.
        case .value(.object(let amount)) where amount["amount"] == nil && amount["currency"]?.text.isBlank ?? true: nil
        case .value(.object(let amount)): amount["currency"].map(\.text)
        case .number, .value, nil: nil
        }
    }

    /// Takes a new text of a number or an amount.
    public mutating func type(_ text: String, into field: CustomField, usual currency: String) {
        let text = String(text.prefix(40))
        custom[field.id] = field.kind == .money
            ? .money(text, currency: self.currency(ofCustom: field.id) ?? currency, isDrafted: false) : .number(text)
    }

    /// Takes a new currency of an amount. The amount can still be the one that a draft came with.
    public mutating func setCurrency(_ text: String, ofCustom id: CustomField.ID) {
        let code = String(text.uppercased().filter { ("A"..."Z").contains($0) }.prefix(3))
        let isDrafted = if case .money(_, _, let isDrafted) = custom[id] { isDrafted } else { true }
        custom[id] = .money(typed(id), currency: code, isDrafted: isDrafted)
    }
}
