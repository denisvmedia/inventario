import Foundation

/// What a person enters for an inventory of their own.
public struct NewInventory: Sendable, Equatable {
    /// The limits of the server.
    public static let longestName = 100
    public static let longestDescription = 200

    /// The icons that the server takes (`go/models/group_icons.go`), in an order that keeps related ones together.
    public static let icons = [
        "🏠", "🏡", "🏘️", "🏰", "🛏️", "🛋️", "🏢", "🏛️", "💼", "💻", "🖨️", "📇", "📦", "🗄️", "🗃️", "🗂️", "📁", "🧰", "🌳", "🌲",
        "🌵", "🌷", "🍀", "⛰️", "🚗", "🚚", "🚲", "✈️", "🧳", "⛵", "🎨", "🎸", "🎮", "📚", "📷", "⚽", "🎲", "🧩", "⭐", "💎",
        "🔥", "⚙️", "🛠️", "🎯", "🏷️", "💡", "🛡️", "🔒", "🧪", "🧷"
    ]

    let name: String
    let currency: String
    let description: String
    let icon: String
    let hasCollectionSet: Bool

    /// Nil when the name is blank or the currency is not a code of three letters. `icon` is one of `icons` or blank.
    public init?(name: String, currency: String, description: String, icon: String, hasCollectionSet: Bool) {
        guard !name.isBlank, let currency = CurrencyCode(currency) else { return nil }
        self.name = name.trimmed
        self.currency = currency.text
        self.description = description.trimmed
        self.icon = icon
        self.hasCollectionSet = hasCollectionSet
    }
}

/// Three letters that name a currency. Whether there is one with this name only the server knows.
public struct CurrencyCode: Sendable, Hashable {
    public let text: String

    public init?(_ text: String) {
        let code = text.trimmed.uppercased()
        guard code.utf8.count == 3, code.utf8.allSatisfy({ (UInt8(ascii: "A")...UInt8(ascii: "Z")).contains($0) })
        else { return nil }
        self.text = code
    }

    /// The one of a region, or the euro.
    public static func usual(in locale: Locale) -> CurrencyCode {
        locale.currency.flatMap { CurrencyCode($0.identifier) } ?? euro
    }

    private static let euro = CurrencyCode(known: "EUR")

    private init(known: String) {
        text = known
    }
}
