import Foundation

/// A decimal number as the server reads it, such as `-1200.50`.
struct PlainDecimal {
    let isNegative: Bool
    /// The digits before the point, without zeros at the start.
    let whole: Substring
    /// The digits after the point, without zeros at the end.
    let decimals: Substring

    var isZero: Bool { whole.isEmpty && decimals.isEmpty }

    /// Nil for a text in any other form.
    init?(_ text: String) {
        guard let parts = text.wholeMatch(of: /([-+]?)([0-9]*)(?:\.([0-9]*))?/) else { return nil }
        let decimals = parts.3 ?? ""
        guard !parts.2.isEmpty || !decimals.isEmpty else { return nil }
        isNegative = parts.1 == "-"
        whole = parts.2.drop { $0 == "0" }
        self.decimals = decimals.lastIndex { $0 != "0" }.map { decimals[...$0] } ?? ""
    }
}

extension String {
    /// A number the way people type it, such as `1 200,50`, in the form that the server reads. Spaces of any width can
    /// separate groups of three digits. A comma separates decimals, never thousands.
    ///
    /// Any other text stays as it is, so that the person can correct it. So does one in a draft that can mean two
    /// numbers: `1,234` was maybe typed by somebody whose comma separates thousands.
    func asNumber(isDrafted: Bool = false) -> String {
        let text = trimmed
        if isDrafted, text.wholeMatch(of: /[-+]?[1-9][0-9]{0,2},[0-9]{3}/) != nil { return self }
        let number = /([-+]?)([0-9]+|[0-9]{1,3}(?:\p{Zs}[0-9]{3})+)?(?:[.,]([0-9]*))?/
        guard let parts = text.wholeMatch(of: number) else { return self }
        let whole = (parts.2 ?? "").replacing(/\p{Zs}/, with: "")
        let decimals = parts.3 ?? ""
        guard !whole.isEmpty || !decimals.isEmpty else { return self }
        return (parts.1 == "-" ? "-" : "") + (whole.isEmpty ? "0" : whole) + (decimals.isEmpty ? "" : ".\(decimals)")
    }

    /// The first characters whose code points fit. The limits of the server count code points, and an emoji can have
    /// several of them. It is never cut.
    public func cut(to limit: Int) -> String {
        guard unicodeScalars.count > limit else { return self }
        var rest = limit
        return String(prefix { character in
            rest -= character.unicodeScalars.count
            return rest >= 0
        })
    }

    /// The ends of texts that people type. One of them finishes each text that is only begun.
    private static let endings = ["111", "AAA", "a@a", "https://a"].flatMap { whole in
        whole.indices.map { whole[$0...] }
    }

    /// Whether typing on can still make this text valid: `1 2` can become `1 200`, and `1200 5` cannot become a number.
    public func canBecome(_ isValid: (String) -> Bool) -> Bool {
        Self.endings.contains { isValid(self + $0) }
    }
}
