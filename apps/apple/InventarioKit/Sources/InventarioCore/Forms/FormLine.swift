import Foundation

/// Why the value of a field does not fit. The raw value is the key of its text.
public enum FieldProblem: String, Sendable, Equatable {
    case webAddress = "web_address_error"
    case email = "email_error"
    case amount = "amount_error"
    case currency = "currency_error"
    /// The one of an amount, below a narrow field.
    case shortCurrency = "currency_short"
    /// `CustomFieldKind.limits` says how many there may be. The same goes for `length`.
    case digits = "digits_error"
    case length = "length_error"
    case choice = "choice_error"
}

/// One line of a short form. Each value is a text.
public struct FormLine: Sendable {
    public enum Kind: String, Sendable {
        case text, email, url, number, decimal, money, currency
    }

    public let key: String
    let kind: Kind
    let isRequired: Bool
    /// Whether the form shows the line for these values.
    let isShown: @Sendable ([String: String]) -> Bool

    public init(
        _ key: String, _ kind: Kind = .text, isRequired: Bool = false,
        isShown: @escaping @Sendable ([String: String]) -> Bool = { _ in true }
    ) {
        self.key = key
        self.kind = kind
        self.isRequired = isRequired
        self.isShown = isShown
    }

    /// Nil for a value that fits. A blank one does.
    public func problem(in value: String) -> FieldProblem? {
        guard !value.isBlank else { return nil }
        return switch kind {
        case .text: nil
        case .email: value.isEmailAddress ? nil : .email
        case .url: value.isWebAddress ? nil : .webAddress
        case .number: Int(value) ?? 0 >= 1 ? nil : .amount
        case .decimal: PlainDecimal(value.asNumber()) == nil ? .amount : nil
        case .money: Amount(value) == nil ? .amount : nil
        case .currency: value.count == 3 ? nil : .currency
        }
    }

    /// Whether typing on can still make the value fit. Until then nothing says that it does not.
    public func canBecomeValid(_ value: String) -> Bool { value.canBecome { problem(in: $0) == nil } }

    /// Whether a form with these lines can be sent.
    public static func isReady(_ lines: [FormLine], with values: [String: String]) -> Bool {
        lines.filter { $0.isShown(values) }.allSatisfy { line in
            let value = values[line.key] ?? ""
            return !(line.isRequired && value.isBlank) && line.problem(in: value) == nil
        }
    }
}
