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

    /// A session and the sign-in that it goes back to. A renewal gives another session of the same sign-in.
    private struct SignedIn: Equatable {
        let session: Session
        /// Counts the sign-ins on this connection.
        let signIn: Int
    }

    private struct Renewal {
        let old: SignedIn
        let task: Task<SignedIn, any Error>
    }

    /// The server has not used the refresh token, so it is still good.
    private struct TokenIsGood: Error {
        let failure: Failure
    }

    /// A session with less time left is renewed before the next call.
    private static let shortestRest: TimeInterval = 15

    public nonisolated let endpoint: Endpoint
    public nonisolated let plane: Plane
    private let transport: Transport
    private let now: @Sendable () -> Date
    /// Strong until `close`: a renewal whose result nobody stores would leave a used token in the store.
    private var keeper: (any SessionKeeper)?
    private var signedIn: SignedIn?
    private var signIns = 0
    /// False when the last attempt to store the session has failed.
    private var isStored = true
    private var phase = Phase.open
    /// The calls with the session.
    private var calls = CallsUnderWay()
    /// The renewal that is under way. It is one for all calls, and it goes on when they are canceled.
    private var renewal: Renewal?
    /// Lets one sign-in or renewal through at once. The answer to one of them would otherwise replace the session of
    /// the other. And a renewal during a sign-in can send a token that the server has ended, for example with a change
    /// of the password. The server then ends every session of the account, the new one included.
    let turn = Gate(limit: 1)

    init(
        to endpoint: Endpoint, on plane: Plane, client: AppClient, session: Session? = nil,
        keeper: (any SessionKeeper)? = nil, clock: any Clock<Duration> = ContinuousClock(),
        now: @escaping @Sendable () -> Date = { Date() }
    ) {
        self.endpoint = endpoint
        self.plane = plane
        signedIn = session.map { SignedIn(session: $0, signIn: 0) }
        self.keeper = keeper
        self.now = now
        transport = Transport(to: endpoint, client: client, clock: clock)
    }

    /// Forgets the session and cancels everything that is under way.
    func close() async {
        phase = .closed
        signedIn = nil
        keeper = nil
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
            // The address can be right although the server, or the proxy in front of it, has a problem.
            throw [.network, .localNetworkDenied, .certificate, .server].contains(failure) ? failure : .unexpected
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
        let url = try endpoint.api(operation)
        guard await turn.enter() else { throw CancellationError() }
        defer { await turn.leave() }
        guard phase == .open else { throw CancellationError() }
        let (value, response) = try await json(
            Call(method: operation.method, url: url, body: .json(body), patience: .session)
        )
        if value[Session.StepField.isNeeded].flag == true {
            return .needsCode(Secret(try value.needed(Session.StepField.token)))
        }
        let session = try Session(value, response, on: plane, of: endpoint, now: now())
        guard phase == .open else { throw CancellationError() }
        signIns += 1
        let (old, new) = (signedIn, SignedIn(session: session, signIn: signIns))
        signedIn = new
        do {
            try await keeper?.sessionChanged(of: self, to: session)
        } catch {
            if signedIn == new { signedIn = old }
            throw error
        }
        isStored = true
        return .signedIn(session.account)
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
    ///
    /// `starts` runs right before each attempt to send them. From then on the server can have the files, whatever the
    /// upload ends with. An error in it stops the upload.
    public func upload(
        _ files: [UploadFile], with operation: APIOperation, _ parameters: String..., recognizes: Bool = false,
        starts: @Sendable () async throws -> Void = {}
    ) async throws -> JSONValue {
        let url = try endpoint.api(operation, parameters)
        // Copying the files takes a while, and somebody else can sign in until it is done.
        let start = try current()
        let form = try await MultipartForm.write(files)
        defer { form.remove() }
        let call = Call(
            method: operation.method, url: url, body: .form(form), patience: .upload(recognizes: recognizes)
        )
        return try await authorized(as: start) { session in
            try await starts()
            return try await self.json(call, as: session).value
        }
    }

    /// Saves the content of an address that the server gave out, and returns its type, such as `image/jpeg`. The
    /// address has to be one of `operation`. More bytes than `limit` are `Failure.tooLarge`, and nothing is saved.
    ///
    /// A signed link is bound to the refresh token it was made for, so it gets no other session than the present one,
    /// and no access token. `Failure.credentials` then means that a new link is needed.
    @discardableResult
    public func fetch(
        _ operation: APIOperation, at address: String, to file: URL, limit: Int? = nil
    ) async throws -> String? {
        guard operation.method == .get, let link = endpoint.api(link: address), operation.matches(link.path) else {
            throw Failure.unexpected
        }
        let call = Call(method: .get, url: link.url, patience: .transfer)
        let target = Target(file: file, limit: limit)
        if link.isSigned { return try await save(call, to: target, as: try current().session, bearer: false) }
        return try await authorized { try await self.save(call, to: target, as: $0) }
    }

    private func current() throws -> SignedIn {
        guard phase == .open else { throw CancellationError() }
        guard let signedIn else { throw Failure.expired }
        return signedIn
    }

    /// What `old` has become, because another call can have renewed it. After the end of a sign-in somebody can sign in
    /// here again, and their session is not for a call of before.
    private func latest(of old: SignedIn) throws -> SignedIn {
        let present = try current()
        guard present.signIn == old.signIn else { throw Failure.expired }
        return present
    }

    /// Does `work` with the session, and once more with a new one when the server refuses it. `start` is the session
    /// that the call has begun with, when that was earlier.
    private func authorized<Result: Sendable>(
        as start: SignedIn? = nil, _ work: (Session) async throws -> Result
    ) async throws -> Result {
        let start = try start ?? current()
        calls.begin()
        defer { calls.end() }
        if !isStored { await storeAgain() }
        var present = try latest(of: start)
        if present.session.expiresAt.timeIntervalSince(now()) < Self.shortestRest {
            present = try await renewed(present)
        }
        do {
            return try await work(present.session)
        } catch Failure.credentials {
            return try await work(try await renewed(present).session)
        }
    }
}

// MARK: - Renewal

extension Connection {
    /// Waits for the renewal that is under way.
    func renewalEnds() async { _ = await renewal?.task.result }

    /// Waits until no call with the session and no renewal is under way. The answer to a call can lead to a renewal.
    func settled() async {
        while !calls.isEmpty || renewal != nil {
            await renewalEnds()
            await withCheckedContinuation { calls.onEnd($0) }
        }
    }

    /// The session that follows `old`, from the renewal that is under way, or that another call has got already.
    private func renewed(_ old: SignedIn) async throws -> SignedIn {
        let present = try latest(of: old)
        guard present == old else { return present }
        let task: Task<SignedIn, any Error>
        if let renewal, renewal.old == old {
            task = renewal.task
        } else {
            task = Task { try await renew(old) }
            renewal = Renewal(old: old, task: task)
        }
        let new = try await task.value
        guard phase == .open, !Task.isCancelled else { throw CancellationError() }
        return new
    }

    private func renew(_ old: SignedIn) async throws -> SignedIn {
        defer { if renewal?.old == old { renewal = nil } }
        guard await turn.enter() else { throw CancellationError() }
        defer { await turn.leave() }
        try expectOpen()
        // Another sign-in can have had its turn before.
        guard signedIn == old else { throw Failure.expired }
        guard old.session.refresh != nil else {
            try await end()
            throw Failure.expired
        }
        try await keeper?.refreshStarts(of: self)
        let session: Session
        do {
            session = try await refresh(old.session)
        } catch {
            try expectOpen()
            if let error = error as? TokenIsGood {
                try? await store(old.session)
                throw error.failure
            }
            // Nobody knows whether the server has used the old token, and it ends every session of an account that
            // sends a used one.
            try await end()
            throw if case Failure.credentials = error { Failure.expired } else { error }
        }
        try expectOpen()
        // The new token stays in memory even when it cannot be stored.
        let new = SignedIn(session: session, signIn: old.signIn)
        signedIn = new
        try await store(session)
        return new
    }

    /// During its turn a renewal has the session for itself, and only `close` can come in between. After it nobody
    /// wants to hear of a failure, and no token may come back into memory. No test covers the two checks after the
    /// answer: `close` would have to come between the answer and the next step of the renewal.
    private func expectOpen() throws {
        guard phase != .closed else { throw CancellationError() }
    }

    private func refresh(_ old: Session) async throws -> Session {
        var call = Call(method: plane.refresh.method, url: try endpoint.api(plane.refresh), patience: .session)
        call.headers = headers(for: call.method, as: old, bearer: false)
        let answer: Answer
        do {
            answer = try await transport.sendAlone(call)
        } catch Unanswered.failed(let failure, let left) {
            throw left ? failure : TokenIsGood(failure: failure)
        } catch {
            throw CancellationError()
        }
        // The server counts the requests before it looks at the token.
        if answer.response.statusCode == 429 { throw TokenIsGood(failure: answer.failure) }
        return try Session(try answer.content(), answer.response, on: plane, of: endpoint, now: now())
    }

    private func end() async throws {
        signedIn = nil
        try await store(nil)
    }

    /// Stores the session, or leaves it to the next call to try again.
    private func store(_ session: Session?) async throws {
        isStored = false
        try await keeper?.sessionChanged(of: self, to: session)
        isStored = true
    }

    /// A session that is only in memory is lost when the app ends. A call can do its work without this, so it does not
    /// wait for a sign-in or a renewal. And during a renewal the token of the session may not get into the store.
    private func storeAgain() async {
        guard await turn.enterNow() else { return }
        defer { await turn.leave() }
        if !isStored, let signedIn { try? await store(signedIn.session) }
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
        await renewalEnds()
        guard let session = signedIn?.session else { return }
        var call = Call(method: plane.logout.method, url: try endpoint.api(plane.logout), patience: .session)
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
        return (try answer.content(), answer.response)
    }

    private func save(
        _ call: Call, to target: Target, as session: Session, bearer: Bool = true
    ) async throws -> String? {
        var call = call
        call.headers = headers(for: call.method, as: session, bearer: bearer)
        call.headers["Accept"] = nil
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
}
