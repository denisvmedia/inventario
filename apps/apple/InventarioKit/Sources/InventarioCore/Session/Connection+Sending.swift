import Foundation

extension Connection {
    func json(
        _ call: Call, as session: Session? = nil
    ) async throws -> (value: JSONValue, response: HTTPURLResponse) {
        var call = call
        call.headers = headers(for: call.method, as: session)
        let answer = try await send(call)
        return (try answer.content(), answer.response)
    }

    func save(
        _ call: Call, to target: Target, as session: Session, bearer: Bool = true
    ) async throws -> String? {
        var call = call
        call.headers = headers(for: call.method, as: session, bearer: bearer)
        call.headers["Accept"] = nil
        // The system does not notice when the end of a compressed file is missing.
        call.headers["Accept-Encoding"] = "identity"
        let answer = try await send(call, to: target)
        guard answer.isSuccess else { throw answer.failure }
        return answer.mimeType
    }

    private func send(_ call: Call, to target: Target? = nil) async throws -> Answer {
        do {
            return if let target {
                try await transport.download(call, to: target)
            } else {
                try await transport.send(call)
            }
        } catch Unanswered.failed(let failure, _) {
            throw failure
        } catch {
            throw CancellationError()
        }
    }

    /// The cookie goes with reads, too: the server binds the links to files that it gives out to the refresh token.
    func headers(for method: HTTPMethod, as session: Session?, bearer: Bool = true) -> [String: String] {
        var headers = ["Accept": "application/json"]
        guard let session else { return headers }
        if bearer { headers["Authorization"] = "Bearer \(session.access.value)" }
        if let refresh = session.refresh { headers["Cookie"] = "\(plane.cookie)=\(refresh.value)" }
        if method != .get, let csrf = session.csrf { headers["X-CSRF-Token"] = csrf.value }
        // The server renews the session of an operator only for a request that names its own address.
        if plane == .operator { headers["Origin"] = endpoint.origin }
        return headers
    }
}
