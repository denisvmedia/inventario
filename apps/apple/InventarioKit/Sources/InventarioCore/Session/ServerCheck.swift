extension Connection {
    /// Finds out whether there is an Inventario server at the address.
    func probe() async throws {
        let answer: JSONValue
        do {
            answer = try await ask(ServerInfo.featureFlags)
        } catch let failure as Failure {
            // The address can be right although the server, or the proxy in front of it, has a problem.
            throw [.network, .localNetworkDenied, .certificate, .server].contains(failure) ? failure : .unexpected
        }
        guard answer["public_scan"].flag != nil, answer["plans"].flag != nil else { throw Failure.unexpected }
    }
}
