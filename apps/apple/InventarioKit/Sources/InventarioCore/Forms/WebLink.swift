import Foundation

extension String {
    /// Whether the server takes this as a web address. It repairs nothing, so each part has to fit as it is written.
    public var isWebAddress: Bool {
        let text = trimmed
        guard text.unicodeScalars.allSatisfy({ $0.value >= 0x20 && $0.value != 0x7F }),
            let start = text.range(of: "://"), ["http", "https"].contains(text[..<start.lowerBound].lowercased())
        else { return false }
        let rest = text[start.upperBound...]
        let address = rest.prefix { $0 != "#" }
        let place = address.prefix { $0 != "?" }
        let fragment = rest[address.endIndex...]
        return Self.isServer(place.prefix { $0 != "/" }) && Self.hasWholeEscapes(place)
            && Self.hasWholeEscapes(fragment)
    }

    /// `text` is the part before the path, such as `me@shop.example:8443`.
    private static func isServer(_ text: Substring) -> Bool {
        let end = text.lastIndex(of: "@")
        if let end, text[..<end].wholeMatch(of: /[-A-Za-z0-9._:~!$&'()*+,;=%@]*/) == nil { return false }
        let host = end.map { text[text.index(after: $0)...] } ?? text
        guard host.firstMatch(of: /[\\ ^`{|}]|%[0-7]/) == nil else { return false }
        guard let parts = host.wholeMatch(of: /(\[[^\]]+\]|[^:]+)(?::([0-9]+))?/) else { return false }
        return parts.2.map { port in Int(port).map { (1...65_535).contains($0) } ?? false } ?? true
    }

    /// Whether two digits of a character follow each percent sign.
    private static func hasWholeEscapes(_ text: Substring) -> Bool {
        text.firstMatch(of: /%(?![0-9A-Fa-f]{2})/) == nil
    }
}
