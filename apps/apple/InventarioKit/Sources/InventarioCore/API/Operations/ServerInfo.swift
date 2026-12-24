/// What a server says about itself to anybody.
enum ServerInfo {
    static let featureFlags = APIOperation(.get, "/feature-flags")
}
