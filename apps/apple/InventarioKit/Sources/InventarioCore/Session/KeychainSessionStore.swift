import Foundation
import Synchronization

/// Keeps the server and its session in one item of the Keychain, so that neither is ever there with the other of
/// another moment.
struct KeychainSessionStore: SessionStore {
    /// The stores of both planes share the mark and the Keychain.
    private static let launch = Mutex(())

    private let plane: Plane
    private let installation: Installation
    private let vault: any Vault

    init(
        plane: Plane, installation: Installation = .ofThisApp,
        vault: any Vault = Keychain(service: "inventario.session")
    ) {
        self.plane = plane
        self.installation = installation
        self.vault = vault
    }

    func read() throws -> SavedConnection? {
        try clearAfterInstallation()
        return try vault.read(plane.rawValue).map(SavedConnection.init(stored:))
    }

    func write(_ value: SavedConnection) throws {
        try clearAfterInstallation()
        try vault.write(value.stored, as: plane.rawValue)
    }

    func clear() throws {
        try vault.delete(plane.rawValue)
    }

    /// The mark comes after the deletion. When one of the two fails, the next call does both again.
    private func clearAfterInstallation() throws {
        try Self.launch.withLock { _ in
            guard try !installation.isMarked() else { return }
            try vault.clear()
            try installation.setMark()
        }
    }
}

// MARK: - The stored form

extension SavedConnection {
    private enum Stored: String {
        case endpoint, scope, session, hasEnded
    }

    fileprivate var stored: Data {
        var value = JSONObject()
        value[Stored.endpoint.rawValue] = .text(endpoint.address)
        value[Stored.scope.rawValue] = .text(scope)
        value[Stored.session.rawValue] = session?.stored
        value[Stored.hasEnded.rawValue] = .flag(hasEnded)
        return JSONValue.object(value).json
    }

    /// An item that nobody can read is not an app without a server: what is kept under the scope would be lost.
    fileprivate init(stored data: Data) throws(Failure) {
        guard let value = try? JSONValue(json: data), let endpoint = try? Endpoint(value[Stored.endpoint].text),
            let scope = try? value.needed(Stored.scope)
        else { throw .storage }
        let session = Session(stored: value[Stored.session])
        // A session that nobody can read any more is over, too.
        let hasEnded = session == nil && (!value[Stored.session].isNull || value[Stored.hasEnded].flag == true)
        self.init(endpoint: endpoint, scope: scope, session: session, hasEnded: hasEnded)
    }
}

extension Session {
    private enum Stored: String {
        case account, access, refresh, csrf, expiresAt
    }

    fileprivate var stored: JSONValue {
        var value = JSONObject()
        value[Stored.account.rawValue] = account.stored
        value[Stored.access.rawValue] = .text(access.value)
        value[Stored.refresh.rawValue] = refresh.map { .text($0.value) }
        value[Stored.csrf.rawValue] = csrf.map { .text($0.value) }
        value[Stored.expiresAt.rawValue] = .number(JSONNumber(Int(expiresAt.timeIntervalSince1970)))
        return .object(value)
    }

    /// Nil when nobody is signed in, or when another version of the app has written the session in another form.
    fileprivate init?(stored value: JSONValue) {
        guard let account = try? Account(value[Stored.account]), let access = try? value.needed(Stored.access),
            let expiresAt = value[Stored.expiresAt].int
        else { return nil }
        func secret(_ field: Stored) -> Secret? { value[field].isNull ? nil : Secret(value[field].text) }
        self.init(
            account: account, access: Secret(access), refresh: secret(.refresh), csrf: secret(.csrf),
            expiresAt: Date(timeIntervalSince1970: TimeInterval(expiresAt))
        )
    }
}
