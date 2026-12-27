import Foundation
import InventarioCore

extension Day {
    /// The day in the language of the person. It is the same day in every time zone. A line never ends inside it.
    var shown: String {
        start.formatted(Date.FormatStyle(date: .abbreviated, time: .omitted, timeZone: .gmt))
            .replacing(" ", with: "\u{A0}")
    }
}

extension Decimal {
    /// An amount as `money` shows it, or the number with the code for a currency that the system does not know.
    func price(in currency: String) -> String {
        let isKnown = Locale.Currency.isoCurrencies.contains { $0.identifier == currency.uppercased() }
        return isKnown ? money(in: currency) : "\(formatted()) \(currency)"
    }
}

/// An address that a browser can open. A value of an item is free text, so only http and https get through.
struct WebAddress: Hashable {
    let url: URL
    /// The address without what every address has.
    let shown: String

    /// Nil for any other text.
    init?(_ text: String) {
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let url = URL(string: text), ["http", "https"].contains(url.scheme?.lowercased()),
            url.host()?.isEmpty == false, let start = text.range(of: "://")
        else { return nil }
        self.url = url
        var shown = text[start.upperBound...]
        while shown.hasSuffix("/") { shown.removeLast() }
        self.shown = String(shown)
    }
}

extension Attachment {
    /// Its kind and its size.
    var details: String {
        let size = size.map { Int64($0).formatted(.byteCount(style: .file)) }
        return [kindText, size].compactMap { $0 }.joined(separator: " · ")
    }

    /// What kind of file it is, in a word.
    var kindText: String {
        if isPhoto { return String(localized: .Item.photoFileName) }
        if mimeType == "application/pdf" { return "PDF" }
        if mimeType.hasPrefix("text/") { return String(localized: .Item.textFile) }
        let ending = title.split(separator: ".", omittingEmptySubsequences: false).dropFirst().last ?? ""
        return (1...5).contains(ending.count) ? ending.uppercased() : String(localized: .Item.documentFileName)
    }
}
