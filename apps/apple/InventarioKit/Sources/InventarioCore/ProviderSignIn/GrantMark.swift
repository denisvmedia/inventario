import CryptoKit
import Foundation
import Network

/// The start of a grant, which says what server has made it: a marker and the SHA-256 of the host. A sign-in ends only
/// at the server it was started on.
enum GrantMark {
    private static let marker = "h1-"

    static func of(_ server: Endpoint) -> String {
        marker + Data(SHA256.hash(data: Data(host(of: server).utf8))).base64URL
    }

    /// Whether the grant can be from this server. An older server writes no mark.
    static func allows(_ grant: String, at server: Endpoint) -> Bool {
        !grant.hasPrefix(marker) || grant.hasPrefix(of(server))
    }

    /// The host as every server and app writes it for the mark. An `Endpoint` has it in small letters and in Punycode
    /// already, without a dot at the end. Here an IPv6 address has no brackets, and one that stands for an IPv4 address
    /// is written as that.
    static func host(of server: Endpoint) -> String {
        guard server.host.hasPrefix("["), let address = IPv6Address(String(server.host.dropFirst().dropLast())) else {
            return server.host
        }
        return address.shortForm
    }
}

extension IPv6Address {
    /// The form of RFC 5952, or that of the IPv4 address in `::ffff:0:0/96`. The system writes the end of an address
    /// such as `::102:304` like an IPv4 address, too.
    fileprivate var shortForm: String {
        if isIPv4Mapped, let address = asIPv4 { return "\(address)" }
        let text = "\(self)"
        guard text.contains(".") else { return text }
        let end = rawValue.suffix(4).map(Int.init)
        return "::" + [end[0] << 8 | end[1], end[2] << 8 | end[3]].map { String($0, radix: 16) }.joined(separator: ":")
    }
}

extension Data {
    /// Base64 with the signs that need no escape in an address, and without the padding.
    var base64URL: String {
        base64EncodedString().replacing("+", with: "-").replacing("/", with: "_").replacing("=", with: "")
    }
}
