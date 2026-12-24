import Foundation

/// Stores the session of a connection. Both calls end with an error when the connection is no longer the active one.
protocol SessionKeeper: AnyObject, Sendable {
    /// Forgets the stored session. The server is about to replace it, so it must not be used once more.
    func refreshStarts(of connection: Connection) async throws
    func sessionChanged(of connection: Connection, to session: Session?) async throws
}

/// The session on one server, and everything that is sent there.
///
/// A call ends with a `Failure`, or with a `CancellationError` when its task was canceled or the connection was
/// closed.
public actor Connection {
    private enum Phase {
        case open, signingOut, closed
    }

    /// A session with less time left is renewed before the next call.
    private static let shortestRest: TimeInterval = 15

    public nonisolated let endpoint: Endpoint
    public nonisolated let plane: Plane
    private let transport: Transport
    private let now: @Sendable () -> Date
    private weak var keeper: (any SessionKeeper)?
    private var session: Session?
    private var phase = Phase.open
    /// The renewal that is under way. It is one for all calls, and it goes on when they are canceled.
    private var renewal: Task<Session, any Error>?

    init(
        to endpoint: Endpoint, on plane: Plane, client: AppClient, session: Session? = nil,
        keeper: (any SessionKeeper)? = nil, clock: any Clock<Duration> = ContinuousClock(),
        now: @escaping @Sendable () -> Date = { Date() }
    ) {
        self.endpoint = endpoint
        self.plane = plane
        self.session = session
        self.keeper = keeper
        self.now = now
        transport = Transport(to: endpoint, client: client, clock: clock)
    }

    /// Forgets the session and cancels everything that is under way.
    func close() async {
        phase = .closed
        session = nil
        await transport.close()
    }
}

// MARK: - Without a session

extension Connection {
    /// Finds out whether there is an Inventario server at the address.
    func probe() async throws {
        let answer: JSONValue
        do {
            answer = try await ask(ServerInfo.featureFlags)
        } catch let failure as Failure {
            throw [.network, .localNetworkDenied, .certificate].contains(failure) ? failure : .unexpected
        }
        guard answer["public_scan"].flag != nil, answer["plans"].flag != nil else { throw Failure.unexpected }
    }

    /// Sends a request that a person makes before signing in, such as the one for a new account.
    public func ask(
        _ operation: APIOperation, _ parameters: String..., body: JSONValue? = nil
    ) async throws -> JSONValue {
        let url = try endpoint.api(operation, parameters)
        return try await json(Call(method: operation.method, url: url, body: body.map(Call.Body.json) ?? .empty)).value
    }

    public func login(email: String, password: Secret) async throws -> SignInResult {
        try await signIn(plane.login, ["email": .text(email), "password": .text(password.value)])
    }

    /// Sends the code of the second step. `token` is the one of `SignInResult.needsCode`.
    public func verify(_ token: Secret, code: Secret, isBackup: Bool) async throws -> SignInResult {
        do {
            let field = isBackup ? "backup_code" : "totp_code"
            return try await signIn(plane.verify, ["mfa_token": .text(token.value), field: .text(code.value.trimmed)])
        } catch Failure.credentials {
            throw Failure.wrongCode
        }
    }

    private func signIn(_ operation: APIOperation, _ body: JSONValue) async throws -> SignInResult {
        let call = Call(method: operation.method, url: try endpoint.api(operation), body: .json(body))
        let (value, response) = try await json(call)
        if value[Session.StepField.isNeeded].flag == true {
            return .needsCode(Secret(try value.needed(Session.StepField.token)))
        }
        let new = try Session(value, response, on: plane, of: endpoint, now: now())
        guard phase == .open else { throw CancellationError() }
        let old = session
        session = new
        do {
            try await keeper?.sessionChanged(of: self, to: new)
        } catch {
            if session == new { session = old }
            throw error
        }
        return .signedIn(new.account)
    }
}

// MARK: - With the session

extension Connection {
    /// Calls an operation. `parameters` take the places in its path in their order.
    ///
    /// Most answers are objects. A plain list is under "data", and an answer without content is an empty object.
    public func api(
        _ operation: APIOperation, _ parameters: String..., query: [URLQueryItem] = [], body: JSONValue? = nil
    ) async throws -> JSONValue {
        let url = try endpoint.api(operation, parameters, query: query)
        let call = Call(method: operation.method, url: url, body: body.map(Call.Body.json) ?? .empty)
        return try await authorized { try await self.json(call, as: $0).value }
    }

    /// Sends files as a form. `recognizes` is for an operation that lets a model look at them.
    public func upload(
        _ files: [UploadFile], with operation: APIOperation, _ parameters: String..., recognizes: Bool = false
    ) async throws -> JSONValue {
        let url = try endpoint.api(operation, parameters)
        let form = try await MultipartForm.write(files)
        defer { form.remove() }
        let call = Call(
            method: operation.method, url: url, body: .form(form), patience: recognizes ? .recognition : .transfer
        )
        return try await authorized { try await self.json(call, as: $0).value }
    }

    /// Saves the content of an address that the server gave out. The address has to be one of `operation`.
    ///
    /// A signed link is bound to the refresh token it was made for, so it gets no other session than the present one,
    /// and no access token. `Failure.credentials` then means that a new link is needed.
    public func fetch(_ operation: APIOperation, at address: String, to file: URL) async throws {
        guard operation.method == .get, let link = endpoint.api(link: address), operation.matches(link.path) else {
            throw Failure.unexpected
        }
        let call = Call(method: .get, url: link.url, patience: .transfer)
        if link.isSigned {
            try await save(call, to: file, as: try current(), bearer: false)
        } else {
            try await authorized { try await self.save(call, to: file, as: $0) }
        }
    }

    private func current() throws -> Session {
        guard phase == .open else { throw CancellationError() }
        guard let session else { throw Failure.expired }
        return session
    }

    private func authorized<Result: Sendable>(
        _ work: (Session) async throws -> Result
    ) async throws -> Result {
        var session = try current()
        if session.expiresAt.timeIntervalSince(now()) < Self.shortestRest { session = try await renewed(session) }
        do {
            return try await work(session)
        } catch Failure.credentials {
            return try await work(try await renewed(session))
        }
    }
}

// MARK: - Renewal

extension Connection {
    /// The session that follows `old`, from the renewal that is under way, or that another call has got already.
    private func renewed(_ old: Session) async throws -> Session {
        let present = try current()
        guard present == old else {
            // After the end of a session somebody else can sign in here. Their session is not for a call of before.
            guard present.account.id == old.account.id else { throw CancellationError() }
            return present
        }
        let renewal = renewal ?? Task { try await renew(old) }
        self.renewal = renewal
        let new = try await renewal.value
        guard phase == .open, !Task.isCancelled else { throw CancellationError() }
        return new
    }

    private func renew(_ old: Session) async throws -> Session {
        defer { renewal = nil }
        guard old.refresh != nil else {
            try await end()
            throw Failure.expired
        }
        try await keeper?.refreshStarts(of: self)
        let new: Session
        do {
            new = try await refresh(old)
        } catch Unanswered.canceled {
            throw CancellationError()
        } catch Unanswered.failed(let failure, left: false) {
            // The server has not seen the old token, so it is still good.
            try await keeper?.sessionChanged(of: self, to: old)
            throw failure
        } catch {
            // Nobody knows whether the server has consumed the old token, and it ends every session of an account
            // that sends a consumed one.
            try await end()
            throw switch error {
            case Unanswered.failed(let failure, _): failure
            case Failure.credentials: Failure.expired
            default: error
            }
        }
        guard phase != .closed else { throw CancellationError() }
        // The new token stays in memory even when it cannot be stored.
        session = new
        try await keeper?.sessionChanged(of: self, to: new)
        return new
    }

    private func refresh(_ old: Session) async throws -> Session {
        var call = Call(method: plane.refresh.method, url: try endpoint.api(plane.refresh))
        call.headers = headers(for: call.method, as: old, bearer: false)
        let answer = try await transport.sendAlone(call)
        let value = try Self.content(of: answer)
        return try Session(value, answer.response, on: plane, of: endpoint, now: now())
    }

    private func end() async throws {
        session = nil
        try await keeper?.sessionChanged(of: self, to: nil)
    }
}

// MARK: - Signing out

extension Connection {
    /// Refuses new calls from now on. A renewal that is under way goes on.
    func beginSignOut() {
        if phase == .open { phase = .signingOut }
    }

    func cancelSignOut() {
        if phase == .signingOut { phase = .open }
    }

    /// Ends the session on the server. A renewal has to finish first, because only its token is good after it.
    func revokeSession() async throws {
        _ = await renewal?.result
        guard let session else { return }
        var call = Call(method: plane.logout.method, url: try endpoint.api(plane.logout))
        call.headers = headers(for: call.method, as: session)
        // Nobody would notice that it was lost on a dead connection.
        _ = try await transport.sendAlone(call)
    }
}

// MARK: - Sending

extension Connection {
    private func json(
        _ call: Call, as session: Session? = nil
    ) async throws -> (value: JSONValue, response: HTTPURLResponse) {
        var call = call
        call.headers = headers(for: call.method, as: session)
        let answer = try await send(call)
        return (try Self.content(of: answer), answer.response)
    }

    private func save(_ call: Call, to file: URL, as session: Session, bearer: Bool = true) async throws {
        var call = call
        call.headers = headers(for: call.method, as: session, bearer: bearer)
        call.headers["Accept"] = nil
        let answer = try await send(call, to: file)
        if !answer.isSuccess { throw Failure(status: answer.response.statusCode, answer: answer.body) }
    }

    private func send(_ call: Call, to file: URL? = nil) async throws -> Answer {
        do {
            return if let file { try await transport.download(call, to: file) } else { try await transport.send(call) }
        } catch Unanswered.failed(let failure, _) {
            throw failure
        } catch {
            throw CancellationError()
        }
    }

    /// The cookie goes with reads, too: the server binds the links to files that it gives out to the refresh token.
    private func headers(for method: HTTPMethod, as session: Session?, bearer: Bool = true) -> [String: String] {
        var headers = ["Accept": "application/json"]
        guard let session else { return headers }
        if bearer { headers["Authorization"] = "Bearer \(session.access.value)" }
        if let refresh = session.refresh { headers["Cookie"] = "\(plane.cookie)=\(refresh.value)" }
        if method != .get, let csrf = session.csrf { headers["X-CSRF-Token"] = csrf.value }
        // The server renews the session of an operator only for a request that names its own address.
        if plane == .operator { headers["Origin"] = endpoint.origin }
        return headers
    }

    private static func content(of answer: Answer) throws(Failure) -> JSONValue {
        guard answer.isSuccess else { throw Failure(status: answer.response.statusCode, answer: answer.body) }
        guard !answer.body.allSatisfy({ " \t\r\n".utf8.contains($0) }) else { return [:] }
        return switch try JSONValue(json: answer.body) {
        case .object(let object): .object(object)
        case .list(let list): ["data": .list(list)]
        case .null, .text: [:]
        case .flag, .number: throw .unexpected
        }
    }
}
