/// Somebody who can tell a server who a person is, such as Google.
public struct SignInProvider: Sendable, Hashable, Identifiable {
    /// The names that the server uses in its addresses.
    enum Name: String {
        case google, github, oidc
    }

    let name: Name
    /// What the server calls it.
    public let label: String

    public var id: String { name.rawValue }

    /// Nil for a provider that the app does not know, and for one without a label.
    public init?(name: String, label: String) {
        guard let name = Name(rawValue: name), !label.isBlank else { return nil }
        self.name = name
        self.label = label
    }
}

extension SignInProvider: WireModel {
    enum Field: String {
        case providers, name
        case label = "display_name"
    }

    static let schemas = [
        WireSchema("apiserver.mobileProviderListResponse", [Field.providers]),
        WireSchema("apiserver.providerListEntry", [Field.name, .label])
    ]

    /// The providers of an answer, each once.
    static func offered(in answer: JSONValue) -> [SignInProvider] {
        answer[Field.providers].list.compactMap {
            SignInProvider(name: $0[Field.name].text, label: $0[Field.label].text)
        }.reduce(into: []) { providers, provider in
            if !providers.contains(where: { $0.name == provider.name }) { providers.append(provider) }
        }
    }
}
