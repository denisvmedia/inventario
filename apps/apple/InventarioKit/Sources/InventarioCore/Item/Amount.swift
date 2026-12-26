import Foundation

/// An amount of money the way people type it: `1 200,50`, `1200.50` or `1200`.
public struct Amount: Sendable, Equatable {
    /// The number as the server reads it.
    public let sent: String

    /// Nil for a text that is no amount or that is less than nothing. A comma separates decimals, never thousands.
    /// `isDrafted` is for a text that comes from a draft: a comma that can mean both makes it no amount.
    public init?(_ text: String, isDrafted: Bool = false) {
        let sent = text.asNumber(isDrafted: isDrafted)
        guard let number = PlainDecimal(sent), !number.isNegative || number.isZero else { return nil }
        self.sent = sent
    }
}
