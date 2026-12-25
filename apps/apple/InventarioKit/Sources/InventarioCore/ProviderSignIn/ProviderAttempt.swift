import CryptoKit
import Foundation
import Security

/// What a person goes to a provider for.
public enum ProviderPurpose: Sendable {
    case signIn
    /// The provider gets connected to the account that is open.
    case link
}

/// One visit to a provider. The server gives the session only to somebody who knows the verifier.
struct ProviderAttempt: Sendable, Confidential {
    let verifier: Secret
    /// Tells the way back from this visit apart from every other.
    let state: String

    init() throws(Failure) {
        verifier = Secret(try Self.random())
        state = try Self.random()
    }

    private var challenge: String { Self.encoded(Data(SHA256.hash(data: Data(verifier.value.utf8)))) }

    /// The page to open in the browser.
    func page(
        of provider: SignInProvider, for purpose: ProviderPurpose, on endpoint: Endpoint
    ) throws(Failure) -> URL {
        var query = [URLQueryItem(name: "code_challenge", value: challenge), URLQueryItem(name: "state", value: state)]
        if purpose == .link { query.append(URLQueryItem(name: "purpose", value: "link")) }
        return try endpoint.api(ProviderSession.start, [provider.id], query: query)
    }

    /// 32 random bytes, which is what the server asks for.
    private static func random() throws(Failure) -> String {
        var bytes = [UInt8](repeating: 0, count: 32)
        guard SecRandomCopyBytes(kSecRandomDefault, bytes.count, &bytes) == errSecSuccess else { throw .unexpected }
        return encoded(Data(bytes))
    }

    /// Base64 with the signs that need no escape in an address, and without the padding.
    private static func encoded(_ data: Data) -> String {
        data.base64EncodedString()
            .replacing("+", with: "-").replacing("/", with: "_").replacing("=", with: "")
    }
}
