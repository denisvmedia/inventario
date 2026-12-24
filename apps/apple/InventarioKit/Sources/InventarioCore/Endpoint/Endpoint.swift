import Foundation
import Network

/// The address of a server. It exists only for an address the app may connect to.
public struct Endpoint: Sendable, Hashable {
    /// Whether this build may use a server on the same computer without encryption. A release never does.
    ///
    /// The simulator lets every plain connection through, whatever the Info.plist says, so the rule is here.
    #if DEBUG
    static let allowsLocalHTTP = true
    #else
    static let allowsLocalHTTP = false
    #endif

    private static let localHosts: Set = ["localhost", "127.0.0.1"]
    private static let apiPath = ["api", "v1"]

    let scheme: String
    /// In the form of an address: Punycode for an international name, brackets around an IPv6 address.
    let host: String
    /// Nil for the usual port of the scheme.
    let port: Int?
    /// The path of a server that is not at the root of its host.
    let prefix: [String]

    /// Reads the address as people type it. "https" is meant when there is no scheme.
    public init(_ address: String) throws(Failure) {
        try self.init(address, allowsLocalHTTP: Self.allowsLocalHTTP)
    }

    /// Only a test says itself what kind of build this is.
    init(_ address: String, allowsLocalHTTP: Bool) throws(Failure) {
        let text = address.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.unicodeScalars.contains(where: Self.isForbidden) else { throw .invalidAddress }
        let (scheme, rest) = Self.splitScheme(text)
        let end = rest.firstIndex(of: "/") ?? rest.endIndex
        let (host, port) = try Self.authority(String(rest[..<end]))
        guard scheme == "https" || scheme == "http" && allowsLocalHTTP && Self.localHosts.contains(host) else {
            throw .invalidAddress
        }
        self.scheme = scheme
        self.host = host
        self.port = port == Self.usualPort(of: scheme) ? nil : port
        prefix = try Self.prefix(String(rest[end...]))
    }

    /// The start of every address of this server.
    public var origin: String { "\(scheme)://\(host)\(port.map { ":\($0)" } ?? "")" }

    /// The address of the API, which is also what the app remembers.
    public var address: String { origin + "/" + (prefix + Self.apiPath).joined(separator: "/") }

    /// The address as people type it. "http://" stays, because such a connection is not private.
    public var label: String {
        let address = ([origin] + prefix).joined(separator: "/")
        return address.hasPrefix("https://") ? String(address.dropFirst("https://".count)) : address
    }
}

extension Endpoint: CustomStringConvertible {
    public var description: String { label }
}

// MARK: - Reading an address

extension Endpoint {
    /// Spaces, control and invisible characters, and the signs that begin a user name, a query, a fragment or an
    /// encoded character. A backslash is a slash for some readers of an address and a letter for others.
    private static func isForbidden(_ scalar: Unicode.Scalar) -> Bool {
        switch scalar.properties.generalCategory {
        case .control, .format, .lineSeparator, .paragraphSeparator, .spaceSeparator: true
        default: "\\@?#%".unicodeScalars.contains(scalar)
        }
    }

    private static func splitScheme(_ text: String) -> (scheme: String, rest: Substring) {
        guard let end = text.range(of: "://"), let first = text.unicodeScalars.first, first.isLetter,
            text[..<end.lowerBound].unicodeScalars.allSatisfy({ $0.isLetter || $0.isDigit || "+.-".contains($0) })
        else { return ("https", text[...]) }
        return (text[..<end.lowerBound].lowercased(), text[end.upperBound...])
    }

    private static func authority(_ text: String) throws(Failure) -> (host: String, port: Int?) {
        if text.hasPrefix("[") {
            guard let end = text.firstIndex(of: "]"), let address = IPv6Address(String(text[..<end].dropFirst())) else {
                throw .invalidAddress
            }
            let rest = text[text.index(after: end)...]
            guard rest.isEmpty || rest.hasPrefix(":") else { throw .invalidAddress }
            return ("[\(address)]", try rest.isEmpty ? nil : portNumber(rest.dropFirst()))
        }
        let parts = text.split(separator: ":", omittingEmptySubsequences: false)
        guard parts.count <= 2 else { throw .invalidAddress }
        return (try hostName(String(parts[0])), try parts.count == 2 ? portNumber(parts[1]) : nil)
    }

    private static func portNumber(_ text: Substring) throws(Failure) -> Int {
        guard text.unicodeScalars.allSatisfy(\.isDigit), let port = Int(text), (1...65_535).contains(port) else {
            throw .invalidAddress
        }
        return port
    }

    /// The name in small letters. An international one is shown in Punycode, so that it cannot pass for another.
    private static func hostName(_ text: String) throws(Failure) -> String {
        let isPlain = text.unicodeScalars.allSatisfy(\.isASCII)
        let encoded = isPlain ? text : URLComponents(string: "https://\(text)/")?.encodedHost
        guard let host = encoded?.lowercased(), host.count <= 253,
            host.split(separator: ".", omittingEmptySubsequences: false).allSatisfy({ !$0.isEmpty }),
            host.unicodeScalars.allSatisfy({ $0.isLetter || $0.isDigit || "._-".contains($0) })
        else { throw .invalidAddress }
        return host
    }

    private static func usualPort(of scheme: String) -> Int { scheme == "https" ? 443 : 80 }

    private static func prefix(_ path: String) throws(Failure) -> [String] {
        guard !path.contains("//") else { throw .invalidAddress }
        var parts = path.split(separator: "/").map(String.init)
        guard parts.allSatisfy(isPlainSegment) else { throw .invalidAddress }
        if parts.suffix(2) == apiPath { parts.removeLast(2) }
        guard !zip(parts, parts.dropFirst()).contains(where: { [$0, $1] == apiPath }) else { throw .invalidAddress }
        return parts
    }

    private static func isPlainSegment(_ text: String) -> Bool {
        text != "." && text != ".." && text.unicodeScalars.allSatisfy(\.isUnreserved)
    }
}

extension Unicode.Scalar {
    fileprivate var isLetter: Bool { ("a"..."z").contains(self) || ("A"..."Z").contains(self) }
    fileprivate var isDigit: Bool { ("0"..."9").contains(self) }
    /// Whether the sign stands for itself everywhere in an address.
    fileprivate var isUnreserved: Bool { isLetter || isDigit || "._~-".unicodeScalars.contains(self) }
}

extension String {
    fileprivate func contains(_ scalar: Unicode.Scalar) -> Bool { unicodeScalars.contains(scalar) }
}

// MARK: - Building an address

extension Endpoint {
    /// The address of an operation. `parameters` take the places in its path in their order.
    func api(
        _ operation: APIOperation, _ parameters: [String] = [], query: [URLQueryItem] = []
    ) throws(Failure) -> URL {
        try url(prefix + Self.apiPath + operation.segments(parameters), query: query)
    }

    /// The address of a page of the web app on this server.
    public func site(_ path: [String]) throws(Failure) -> URL {
        try url(prefix + path)
    }

    private func url(_ segments: [String], query: [URLQueryItem] = []) throws(Failure) -> URL {
        // An empty or a relative step would make it the address of something else.
        guard segments.allSatisfy({ !$0.isEmpty && $0 != "." && $0 != ".." }) else { throw .unexpected }
        var text = origin + "/" + segments.map(Self.encodedSegment).joined(separator: "/")
        if !query.isEmpty {
            text += "?" + query.map { "\(Self.encodedValue($0.name))=\(Self.encodedValue($0.value ?? ""))" }
                .joined(separator: "&")
        }
        guard let url = URL(string: text, encodingInvalidCharacters: false), owns(url) else { throw .unexpected }
        return url
    }

    /// Escapes what Go escapes in a path. The router of the server compares an address that is written in another way
    /// in its encoded form.
    private static func encodedSegment(_ text: String) -> String {
        encoded(text) { $0.isUnreserved || "$&+,:;=@".contains($0) }
    }

    /// Escapes everything that has a meaning in a query. A plus sign would arrive as a space.
    private static func encodedValue(_ text: String) -> String {
        encoded(text, keeping: \.isUnreserved)
    }

    private static func encoded(_ text: String, keeping isKept: (Unicode.Scalar) -> Bool) -> String {
        text.utf8.reduce(into: "") { result, byte in
            let scalar = Unicode.Scalar(byte)
            result += scalar.isASCII && isKept(scalar) ? String(scalar) : String(format: "%%%02X", Int(byte))
        }
    }
}

// MARK: - Reading a link

extension Endpoint {
    /// Whether an address is on this server: the same scheme, host and port, and no user name.
    public func owns(_ url: URL) -> Bool {
        guard let parts = URLComponents(url: url, resolvingAgainstBaseURL: true) else { return false }
        return parts.scheme?.lowercased() == scheme && parts.encodedHost?.lowercased() == host
            && (parts.port ?? Self.usualPort(of: scheme)) == port ?? Self.usualPort(of: scheme)
            && parts.user == nil && parts.password == nil
    }

    /// Whether an address can be a link that the people of this server share. The port tells the servers of one host
    /// apart. The scheme does not: behind a proxy that adds HTTPS, a server can take its own address for a plain one.
    private func shares(_ url: URL) -> Bool {
        guard let parts = URLComponents(url: url, resolvingAgainstBaseURL: true),
            let scheme = parts.scheme?.lowercased(), ["https", "http"].contains(scheme),
            parts.encodedHost?.lowercased() == host, parts.user == nil, parts.password == nil
        else { return false }
        let usual = Self.usualPort(of: scheme)
        let other = parts.port ?? usual
        return other == port ?? Self.usualPort(of: self.scheme) || other == usual && port == nil
    }

    /// Whether a cookie with this domain is for the host of this server, and not for the domain above it.
    func isHost(_ domain: String) -> Bool {
        let name = domain.hasPrefix(".") ? String(domain.dropFirst()) : domain
        return name.lowercased() == host || "[\(name.lowercased())]" == host
    }

    /// A link to something on this server, taken apart.
    struct Link {
        /// The parts of the path as they are written, without the one after a slash at the end.
        let segments: [String]
        let query: String?
    }

    /// A link to an operation of the API. Whoever knows a signed one may read the file.
    struct APILink: Confidential {
        let url: URL
        /// The parts of the path below `/api/v1`.
        let path: ArraySlice<String>
        /// Whether the link itself says that its bearer may read the file.
        let isSigned: Bool
    }

    /// Reads a whole address of this server, or a path on it. Nil for everything else.
    func link(_ text: String) -> Link? { link(text, if: owns) }

    private func link(_ text: String, if isOurs: (URL) -> Bool) -> Link? {
        let isPath = text.hasPrefix("/") && !text.hasPrefix("//")
        guard let url = URL(string: isPath ? origin + text : text, encodingInvalidCharacters: false), isOurs(url),
            let parts = URLComponents(url: url, resolvingAgainstBaseURL: true), parts.fragment == nil
        else { return nil }
        var segments = parts.percentEncodedPath.split(separator: "/", omittingEmptySubsequences: false).dropFirst()
        if segments.last?.isEmpty == true { segments.removeLast() }
        // A proxy can decode a step up or a slash before it looks at the path.
        let isPlain = segments.allSatisfy { segment in
            guard let step = segment.removingPercentEncoding else { return false }
            return !step.isEmpty && step != "." && step != ".." && !step.contains { $0 == "/" || $0 == "\\" }
        }
        return isPlain ? Link(segments: segments.map(String.init), query: parts.percentEncodedQuery) : nil
    }

    /// The address of a link to the API, or nil when the link leads somewhere else. The server does not know the path
    /// that a proxy adds, so a link without a host can lack it.
    func api(link text: String) -> APILink? {
        guard let link = link(text) else { return nil }
        let base = prefix + Self.apiPath
        let path: ArraySlice<String>
        if link.segments.starts(with: base) {
            path = link.segments.dropFirst(base.count)
        } else if text.hasPrefix("/"), link.segments.starts(with: Self.apiPath) {
            path = link.segments.dropFirst(Self.apiPath.count)
        } else {
            return nil
        }
        let address = ([origin] + base + path).joined(separator: "/") + (link.query.map { "?\($0)" } ?? "")
        guard let url = URL(string: address, encodingInvalidCharacters: false), owns(url) else { return nil }
        let isSigned = link.query?.split(separator: "&").contains { $0.hasPrefix("sig=") } ?? false
        return APILink(url: url, path: path, isSigned: isSigned)
    }

    /// The address of a link to a file of an inventory, or nil when the link leads somewhere else.
    public func download(_ text: String) -> URL? {
        guard let link = api(link: text), link.path.count > 2, link.path.starts(with: ["files", "download"]) else {
            return nil
        }
        return link.url
    }

    /// The parts of a link to a page of the web app that has `count` of them. The path that a proxy adds can be
    /// missing.
    private func page(_ text: String, count: Int) -> [String]? {
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.hasPrefix("/"), var parts = link(text)?.segments else { return nil }
        if parts.count == prefix.count + count, parts.starts(with: prefix) { parts.removeFirst(prefix.count) }
        return parts.count == count ? parts.compactMap(\.removingPercentEncoding) : nil
    }

    /// What the text of a QR code points to, or nil when it is no label of this server.
    public func label(_ text: String) -> ItemLabel? {
        guard let page = page(text, count: 4), page[0] == "g", !page[1].isBlank, !page[3].isBlank else { return nil }
        return switch page[2] {
        case "commodities": ItemLabel(inventory: page[1], target: .item(page[3]))
        case "areas": ItemLabel(inventory: page[1], target: .area(page[3]))
        default: nil
        }
    }

    /// The token of an invitation, from the token itself or from a link that ends in `/invite/<token>`.
    public func invitation(_ text: String) -> String? {
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard text.contains("/") else { return Self.isInvitation(text) ? text : nil }
        guard !text.hasPrefix("/"), let end = link(Self.withEncodedHost(text), if: shares)?.segments.suffix(2),
            end.first == "invite", let token = end.last?.removingPercentEncoding, Self.isInvitation(token)
        else { return nil }
        return token
    }

    /// A link as a person has it, with an international name of its host in Punycode. Any other text stays as it is.
    private static func withEncodedHost(_ text: String) -> String {
        guard let start = text.range(of: "://")?.upperBound else { return text }
        let end = text[start...].firstIndex { "/:?#".contains($0) } ?? text.endIndex
        guard let host = try? hostName(String(text[start..<end])) else { return text }
        return text.replacingCharacters(in: start..<end, with: host)
    }

    private static func isInvitation(_ text: String) -> Bool {
        text.unicodeScalars.count >= 20
            && text.unicodeScalars.allSatisfy { $0.isLetter || $0.isDigit || "_-".contains($0) }
    }
}

/// What a printed label stands for.
public struct ItemLabel: Sendable, Hashable {
    public enum Target: Sendable, Hashable {
        case item(String)
        case area(String)
    }

    /// The short name of the inventory.
    public let inventory: String
    public let target: Target
}
