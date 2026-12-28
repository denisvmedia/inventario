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

    private var challenge: String { Data(SHA256.hash(data: Data(verifier.value.utf8))).base64URL }

    /// The page to open in the browser.
    func page(
        of provider: SignInProvider, for purpose: ProviderPurpose, on endpoint: Endpoint
    ) throws(Failure) -> URL {
        var query = [URLQueryItem(name: "code_challenge", value: challenge), URLQueryItem(name: "state", value: state)]
        // Older servers ignore this preference and show their return page in the same web session.
        query.append(URLQueryItem(name: "return", value: "redirect"))
        if purpose == .link { query.append(URLQueryItem(name: "purpose", value: "link")) }
        return try endpoint.api(ProviderSession.start, [provider.id], query: query)
    }

    /// 32 random bytes, which is what the server asks for.
    private static func random() throws(Failure) -> String {
        var bytes = [UInt8](repeating: 0, count: 32)
        guard SecRandomCopyBytes(kSecRandomDefault, bytes.count, &bytes) == errSecSuccess else { throw .unexpected }
        return Data(bytes).base64URL
    }
}
