/// What the address says with which the browser comes back from a provider.
enum ProviderReturn: Sendable, Equatable {
    /// Stands for the visit, for one use and about a minute.
    case grant(Secret)
    case failure(Failure)

    /// The server uses this scheme for every build of the app. The web session takes the address from the page, so the
    /// app does not register the scheme with the system.
    static let scheme = "uk.vojt.denis.inventario"
    private static let start = scheme + ":/oauth2redirect?"
    private static let longestAddress = 8192

    /// Nil for an address that is not the way back from the visit with this `state`. Everything has to be as the server
    /// writes it. A grant of another server than `server` is a failure.
    init?(_ address: String, state: String, server: Endpoint) {
        guard address.utf8.count <= Self.longestAddress, address.hasPrefix(Self.start) else { return nil }
        let pairs = address.dropFirst(Self.start.count).split(separator: "&", omittingEmptySubsequences: false)
            .map { $0.split(separator: "=", maxSplits: 1, omittingEmptySubsequences: false) }
        guard pairs.count == 2, pairs.allSatisfy({ $0.count == 2 }) else { return nil }
        let values = Dictionary(pairs.map { ($0[0], $0[1]) }) { first, _ in first }
        guard let given = values["state"], given == state else { return nil }
        switch (values["grant"], values["error"]) {
        case (let grant?, nil):
            guard grant.wholeMatch(of: /[A-Za-z0-9_-]{1,7000}/) != nil else { return nil }
            self = GrantMark.allows(String(grant), at: server) ? .grant(Secret(String(grant))) : .failure(.ssoExpired)
        case (nil, "canceled"): self = .failure(.ssoCanceled)
        case (nil, "provider_unavailable"): self = .failure(.ssoUnavailable)
        default: return nil
        }
    }
}
