import Foundation

/// The operation that gives out a new link to a file, and the place of the link in its answer.
struct LinkSource: Sendable {
    let operation: APIOperation
    let parameters: [String]
    let link: @Sendable (JSONValue) -> String?
}

/// A download that has worked.
struct Download: Sendable, Confidential {
    /// Such as `image/jpeg`. Nil when the server does not name one.
    let mimeType: String?
    /// The link that was used.
    let link: String
}

extension Connection {
    /// Saves the content of an address that the server gave out, and returns its type, such as `image/jpeg`. The
    /// address has to be one of `operation`. More bytes than `limit` are `Failure.tooLarge`, and nothing is saved.
    ///
    /// A signed link is bound to the refresh token it was made for, so it gets no other session than the present one,
    /// and no access token. `Failure.credentials` then means that a new link is needed.
    @discardableResult
    public func fetch(
        _ operation: APIOperation, at address: String, to file: URL, limit: Int? = nil
    ) async throws -> String? {
        calls.begin()
        defer { calls.end() }
        let link = try link(address, of: operation)
        let call = Call(method: .get, url: link.url, patience: .transfer)
        let target = Target(file: file, limit: limit)
        if link.isSigned { return try await save(call, to: target, as: try current().session, bearer: false) }
        return try await authorized { try await self.save(call, to: target, as: $0) }
    }

    /// Does the same for a signed link that can be too old. `known` came with a list. When there is none, or the
    /// server refuses it, `source` gives another one, once. `Failure.missing` means that the server has none.
    ///
    /// A refused link says nothing about the session, so the session is renewed only when the server does not take it
    /// for the question to `source`. From the first request to the last, all of this is one call for `settled`.
    func fetch(
        _ operation: APIOperation, at known: String?, or source: LinkSource, to file: URL, limit: Int? = nil,
        since start: SignedIn
    ) async throws -> Download {
        let start = try latest(of: start)
        calls.begin()
        defer { calls.end() }
        func open(_ address: String, as session: Session) async throws -> Download {
            let call = Call(method: .get, url: try link(address, of: operation).url, patience: .transfer)
            let target = Target(file: file, limit: limit)
            return Download(mimeType: try await save(call, to: target, as: session, bearer: false), link: address)
        }
        if let known {
            do {
                return try await open(known, as: start.session)
            } catch Failure.credentials {}
        }
        let question = Call(
            method: source.operation.method, url: try endpoint.api(source.operation, source.parameters)
        )
        // Another call can renew the session at any moment, and the link is good only with the one that asked for it.
        let (address, session) = try await authorized(as: start) { session in
            (source.link(try await self.json(question, as: session).value), session)
        }
        try latest(of: start)
        guard let address else { throw Failure.missing }
        do {
            return try await open(address, as: session)
        } catch Failure.credentials {
            // The text of that failure is about signing in.
            throw Failure.unexpected
        }
    }

    /// The sign-in of this moment, for a request that has to wait before it can be sent. Somebody else can sign in
    /// until then. The failure is the one of a request without a session.
    func signInNow() -> Result<SignedIn, any Error> { Result { try current() } }

    private func link(_ address: String, of operation: APIOperation) throws(Failure) -> Endpoint.APILink {
        guard operation.method == .get, let link = endpoint.api(link: address), operation.matches(link.path) else {
            throw .unexpected
        }
        return link
    }
}

// MARK: - Uploads

extension Connection {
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
}
