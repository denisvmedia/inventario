import Foundation

/// What the server has found on the photos of a form, and what of it is in the form. The device keeps it with the form.
public struct RecognizedPhotos: Sendable, Equatable, Codable {
    public enum State: String, Sendable, Codable {
        case running, done
        /// There was an answer, and nothing in it.
        case nothing
        case failed
        /// The server has no recognition.
        case unavailable
    }

    public var state: State
    /// The first one is in the form until the person chooses another one.
    public internal(set) var products: [ScannedProduct] = []
    /// The place of the product in the form among `products`.
    public internal(set) var chosen = 0
    /// The fields that have a suggestion which the person has not changed.
    public internal(set) var suggested: Set<FormField> = []
    /// The tags and the web links that the form has from the product.
    var tags: [String] = []
    var links: [String] = []

    public init(_ state: State) { self.state = state }
}

extension ItemForm {
    /// Takes over the values of a product. A field that the person has written in stays as it is, and so does the one
    /// that has the keyboard. What an earlier product has suggested goes away.
    public mutating func use(
        _ index: Int, of products: [ScannedProduct], in context: FormContext, tags: [ItemTag],
        focus: FormField? = nil
    ) {
        guard !isPromoting, !areValuesSaved, products.indices.contains(index) else { return }
        var recognized = recognized ?? RecognizedPhotos(.done)
        recognized.state = .done
        recognized.products = products
        recognized.chosen = index
        let suggestion = Suggestion(products[index], in: context, for: self)
        let held = focus.map(Suggestion.together) ?? []
        for field in Suggestion.fields where !held.contains(field) { put(suggestion, into: field, &recognized) }
        merge(suggestion, &recognized, known: tags)
        self.recognized = recognized
    }

    /// The person leaves a field, which gets its suggestion now if they have written nothing.
    public mutating func suggest(leaving left: FormField, in context: FormContext) {
        guard !isPromoting, !areValuesSaved, var recognized, recognized.state == .done,
            recognized.products.indices.contains(recognized.chosen)
        else { return }
        let suggestion = Suggestion(recognized.products[recognized.chosen], in: context, for: self)
        for field in Suggestion.fields where Suggestion.together(left).contains(field) {
            if written?.contains(field) != true { put(suggestion, into: field, &recognized) }
        }
        self.recognized = recognized
    }

    /// What a field that is empty would get as its suggestion. The person has the keyboard in it, or it had one when
    /// the answer came.
    public func pendingSuggestion(for field: FormField, in context: FormContext) -> String {
        guard isUnsaved, let recognized, recognized.state == .done, written?.contains(field) != true,
            recognized.products.indices.contains(recognized.chosen), let path = FormValues.path(of: field),
            values[keyPath: path].isBlank
        else { return "" }
        return Suggestion(recognized.products[recognized.chosen], in: context, for: self).texts[field] ?? ""
    }

    /// Whether the person has not entered anything yet.
    public var isUntouched: Bool { written == nil }

    /// Notes what the person has changed since `old`. It is theirs from now on.
    public mutating func note(changesSince old: FormValues) {
        var changed = FormValues.texts.filter { values[keyPath: $0.path] != old[keyPath: $0.path] }.map(\.field)
        if values.tags != old.tags { changed.append(.tags) }
        note(writtenIn: changed)
    }

    /// Notes that the person has chosen the values of these fields, also when they are the ones from before.
    public mutating func note(writtenIn fields: [FormField]) {
        guard !fields.isEmpty else { return }
        written = (written ?? []).union(fields)
        recognized?.suggested.subtract(fields)
    }

    /// Without a suggestion, the field gets back what the form has begun with.
    private mutating func put(
        _ suggestion: Suggestion, into field: FormField, _ recognized: inout RecognizedPhotos
    ) {
        guard let path = FormValues.path(of: field), isFree(field, path, recognized) else { return }
        let text = suggestion.texts[field] ?? ""
        values[keyPath: path] = text.isBlank ? base[keyPath: path] : text
        if text.isBlank { recognized.suggested.remove(field) } else { recognized.suggested.insert(field) }
    }

    /// Whether a suggestion may take the place of what is in the field. The form begins with some values, such as one
    /// piece, and those are nobody's.
    private func isFree(
        _ field: FormField, _ path: KeyPath<FormValues, String>, _ recognized: RecognizedPhotos
    ) -> Bool {
        if recognized.suggested.contains(field) || values[keyPath: path].isBlank { return true }
        return values[keyPath: path] == base[keyPath: path] && written?.contains(field) != true
    }

    /// Tags and web links are lists, so the ones of the product go next to those of the person.
    private mutating func merge(
        _ suggestion: Suggestion, _ recognized: inout RecognizedPhotos, known: [ItemTag]
    ) {
        func isSame(_ left: String, _ right: String) -> Bool { left.caseInsensitiveCompare(right) == .orderedSame }
        values.tags.removeAll(where: recognized.tags.contains)
        let tags = suggestion.tags.map { label in known.first { isSame($0.label, label) }?.slug ?? label }
        recognized.tags = tags.filter { tag in !values.tags.contains { isSame($0, tag) } }
        values.tags += recognized.tags

        let links = values.webLinks.entries.filter { !recognized.links.contains($0) }
        recognized.links = suggestion.links.filter { !links.contains($0) }
        // A text that the person still types keeps its form.
        if links + recognized.links != values.webLinks.entries {
            values.webLinks = (links + recognized.links).joined(separator: "\n")
        }
        for (field, isMarked) in [(FormField.tags, !recognized.tags.isEmpty), (.webLinks, !recognized.links.isEmpty)] {
            if isMarked { recognized.suggested.insert(field) } else { recognized.suggested.remove(field) }
        }
    }

    /// Whether this is an amount as the server writes it, and one that it takes.
    fileprivate func fits(amount: String) -> Bool {
        PlainDecimal(amount) != nil && Self.problem(inAmount: amount, isDrafted: false) == nil
    }
}

/// The values of a product as the fields of a form take them. What does not fit is left out.
private struct Suggestion {
    static let fields: [FormField] = [
        .name, .brand, .model, .serial, .notes, .type, .quantity, .price, .currency, .purchased, .warranty, .shortName
    ]

    /// The fields that get a suggestion only together.
    static func together(_ field: FormField) -> Set<FormField> {
        [.price, .currency].contains(field) ? [.price, .currency] : [field]
    }

    private(set) var texts: [FormField: String] = [:]
    let tags: [String]
    let links: [String]

    init(_ product: ScannedProduct, in context: FormContext, for form: ItemForm) {
        func text(_ name: String) -> String { product.values[name]?.text.trimmed ?? "" }
        func list(_ name: String) -> [String] {
            var seen: Set<String> = []
            return (product.values[name]?.texts ?? []).map(\.trimmed)
                .filter { !$0.isEmpty && seen.insert($0.lowercased()).inserted }
        }
        tags = list("tags").map { $0.cut(to: ItemTag.longestLabel) }
        links = list("urls").filter(\.isWebAddress)
        // `FormValues` cuts what is too long.
        texts = [
            .name: text("name"), .brand: text("brand"), .model: text("model"), .serial: text("serial_number"),
            .notes: text("comments"), .shortName: text("short_name"),
            .type: context.types.first { $0.slug == text("type") }?.slug ?? "",
            .quantity: Self.pieces(text("quantity")), .purchased: Self.day(text("purchase_date")),
            .warranty: Self.day(text("warranty_expires_at"))
        ]
        let price = Self.price(text("original_price"), text("original_price_currency"), in: context, for: form)
        texts[.price] = price?.amount
        texts[.currency] = price?.currency
    }

    private static func pieces(_ text: String) -> String {
        guard let number = PlainDecimal(text), !number.isNegative, number.decimals.isEmpty, !number.whole.isEmpty,
            number.whole.count <= FormValues.mostDigitsOfQuantity
        else { return "" }
        return String(number.whole)
    }

    private static func day(_ text: String) -> String { Day(String(text.prefix(10)))?.text ?? "" }

    /// A currency makes sense only together with its price, and a price only in its currency. So there is neither when
    /// the person has written a price, or a currency other than that of the product.
    private static func price(
        _ amount: String, _ code: String, in context: FormContext, for form: ItemForm
    ) -> (amount: String, currency: String)? {
        let isOurs = form.recognized?.suggested.contains(.price) == true
        guard isOurs || form.values.price.isBlank, form.fits(amount: amount) else { return nil }
        let known = code.uppercased().wholeMatch(of: /[A-Z]{3}/).map { String($0.output) }
        let isWritten = form.written?.contains(.currency) == true
        guard isWritten else { return (amount, known ?? context.currency) }
        return known == nil || known == form.values.currency ? (amount, form.values.currency) : nil
    }
}
