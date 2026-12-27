/// Signing in with a provider, in the way the server has for apps.
enum ProviderSession {
    static let providers = APIOperation(.get, "/auth/oauth/mobile/providers")
    /// A page for the browser. The app only builds its address.
    static let start = APIOperation(.get, "/auth/oauth/mobile/{provider}/start")
    static let exchange = APIOperation(.post, "/auth/oauth/mobile/exchange")
}
