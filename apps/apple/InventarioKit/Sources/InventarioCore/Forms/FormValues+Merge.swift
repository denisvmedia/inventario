import Foundation

extension FormValues {
    /// The fields with a text, and where each one is.
    static let texts: [(field: FormField, path: WritableKeyPath<FormValues, String> & Sendable)] = [
        (.name, \.name), (.type, \.type), (.quantity, \.quantity), (.area, \.area), (.brand, \.brand),
        (.model, \.model), (.serial, \.serial), (.notes, \.notes), (.price, \.price), (.currency, \.currency),
        (.value, \.value), (.purchased, \.purchased), (.seller, \.seller), (.warranty, \.warranty),
        (.warrantyNotes, \.warrantyNotes), (.shortName, \.shortName), (.moreSerials, \.moreSerials),
        (.partNumbers, \.partNumbers), (.webLinks, \.webLinks)
    ]

    /// Nil for a field that is no text, such as the tags.
    static func path(of field: FormField) -> WritableKeyPath<FormValues, String>? {
        texts.first { $0.field == field }?.path
    }

    /// Puts what has changed here since `base` on top of `theirs`, which somebody else has saved in the meantime.
    /// `both` are the fields that both sides have changed, each in another way. They have the value from here.
    func merged(
        into theirs: FormValues, since base: FormValues, in context: FormContext
    ) -> (values: FormValues, both: [FormField]) {
        var values = theirs
        var both: [FormField] = []
        func take(_ field: FormField, isSame: (FormValues, FormValues) -> Bool, _ copy: () -> Void) {
            guard !isSame(self, base) else { return }
            if !isSame(theirs, base), !isSame(theirs, self) { both.append(field) }
            copy()
        }
        for (field, path) in Self.texts {
            take(field, isSame: { Self.isSame($0[keyPath: path], $1[keyPath: path], in: field) }, {
                values[keyPath: path] = self[keyPath: path]
            })
        }
        take(.tags, isSame: { $0.tags == $1.tags }, { values.tags = tags })
        for id in Set(custom.keys).union(base.custom.keys).sorted() {
            take(.custom(id), isSame: { $0.value(of: id, in: context).means($1.value(of: id, in: context)) }, {
                values.custom[id] = custom[id]
            })
        }
        return (values, both)
    }

    /// Whether the server would keep the same for both.
    func isSame(as other: FormValues, in context: FormContext) -> Bool {
        tags == other.tags
            && Self.texts.allSatisfy { Self.isSame(self[keyPath: $0.path], other[keyPath: $0.path], in: $0.field) }
            && Set(custom.keys).union(other.custom.keys).allSatisfy {
                value(of: $0, in: context).means(other.value(of: $0, in: context))
            }
    }

    private func value(of id: CustomField.ID, in context: FormContext) -> JSONValue {
        custom[id]?.sent(of: context.field(id), currency: context.currency) ?? .null
    }

    private static func isSame(_ left: String, _ right: String, in field: FormField) -> Bool {
        switch field {
        case .price, .value: JSONValue.text(left.asNumber()).means(.text(right.asNumber()))
        case .moreSerials, .partNumbers, .webLinks: left.entries == right.entries
        default: left.trimmed == right.trimmed
        }
    }
}

extension JSONValue {
    /// Whether the server takes both for the same value. It writes numbers in its own way.
    fileprivate func means(_ other: JSONValue) -> Bool {
        switch (self, other) {
        case (.object(let left), .object(let right)):
            Set(left.names).union(right.names).allSatisfy { self[$0].means(other[$0]) }
        case (.number, .number), (.number, .text), (.text, .number), (.text, .text):
            if let left = PlainDecimal(text), let right = PlainDecimal(other.text) {
                left.whole == right.whole && left.decimals == right.decimals
                    && (left.isNegative == right.isNegative || left.isZero)
            } else {
                text.trimmed == other.text.trimmed
            }
        default: self == other
        }
    }
}
