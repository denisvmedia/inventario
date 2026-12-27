import Foundation

/// An amount of money the way people type it: `1 200,50`, `1200.50` or `1200`.
public struct Amount: Sendable, Equatable {
    /// The number as the server reads it.
    public let sent: String

    /// Nil for a text that is no amount or that is less than nothing. A comma separates decimals, never thousands.
    public init?(_ text: String) {
        let text = text.trimmed.replacing(/[\u{00A0}\u{202F}\u{2009}]/, with: " ")
        guard text.wholeMatch(of: /([0-9]+|[0-9]{1,3}( [0-9]{3})+)([.,][0-9]+)?/) != nil else { return nil }
        sent = text.replacing(" ", with: "").replacing(",", with: ".")
    }
}
