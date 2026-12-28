/// Signing in with a provider, in the way the server has for apps.
enum ProviderSession {
    static let providers = APIOperation(.get, "/auth/oauth/mobile/providers")
    /// A page for the browser. The app only builds its address.
    static let start = APIOperation(.get, "/auth/oauth/mobile/{provider}/start")
    static let exchange = APIOperation(.post, "/auth/oauth/mobile/exchange")
    static let identities = APIOperation(.get, "/auth/oauth/identities")
    static let link = APIOperation(.post, "/auth/oauth/mobile/link")
    static let disconnect = APIOperation(.delete, "/auth/oauth/{provider}")
}
