import Foundation
import Synchronization

/// Keeps the address of the server in the settings of the app and the session in the Keychain.
public struct KeychainSessionStore: SessionStore {
    private enum Key {
        static let isInstalled = "connection.installed"
        static let probe = "installation"
    }

    /// The stores of both planes share the mark and the Keychain.
    private static let installation = Mutex(())

    private let plane: Plane
    /// The name of the settings of a test. Nil for those of the app.
    private let suite: String?
    private let vault: any Vault

    public init(plane: Plane) {
        self.init(plane: plane, suite: nil, vault: Keychain(service: "inventario.session"))
    }

    init(plane: Plane, suite: String?, vault: any Vault) {
        self.plane = plane
        self.suite = suite
        self.vault = vault
    }

    private var settings: UserDefaults { suite.flatMap(UserDefaults.init(suiteName:)) ?? .standard }
    private var endpointKey: String { "connection.\(plane.rawValue).endpoint" }
    private var scopeKey: String { "connection.\(plane.rawValue).scope" }

    public func read() throws -> SavedConnection? {
        try clearAfterInstallation()
        guard let address = settings.string(forKey: endpointKey), let endpoint = try? Endpoint(address) else {
            return nil
        }
        let session = try vault.read(plane.rawValue).flatMap { Session(stored: $0, for: endpoint) }
        return SavedConnection(
            endpoint: endpoint, scope: settings.string(forKey: scopeKey) ?? UUID().uuidString, session: session
        )
    }

    public func write(_ value: SavedConnection) throws {
        try clearAfterInstallation()
        // Without a session the old one goes first: after an error in between, nobody is signed in on the old server.
        if value.session == nil { try vault.delete(plane.rawValue) }
        settings.set(value.endpoint.address, forKey: endpointKey)
        settings.set(value.scope, forKey: scopeKey)
        if let session = value.session { try vault.write(session.stored(for: value.endpoint), as: plane.rawValue) }
    }

    /// Keychain items outlive the removal of an app, and its settings do not. So an app without the mark is new here,
    /// and what it finds belongs to an installation that is gone.
    private func clearAfterInstallation() throws {
        try Self.installation.withLock { _ in
            guard !settings.bool(forKey: Key.isInstalled) else { return }
            // Before the first unlock of the device the settings look empty, too. The Keychain takes nothing then, so
            // a write tells the two apart.
            try vault.write(Data(), as: Key.probe)
            guard !settings.bool(forKey: Key.isInstalled) else { return }
            try vault.clear()
            settings.set(true, forKey: Key.isInstalled)
        }
    }
}

extension Session {
    private enum Stored: String {
        case endpoint, account, access, refresh, csrf, expiresAt
    }

    /// The session with the server it belongs to.
    fileprivate func stored(for endpoint: Endpoint) -> Data {
        var value = JSONObject()
        value[Stored.endpoint.rawValue] = .text(endpoint.address)
        value[Stored.account.rawValue] = account.stored
        value[Stored.access.rawValue] = .text(access.value)
        value[Stored.refresh.rawValue] = refresh.map { .text($0.value) }
        value[Stored.csrf.rawValue] = csrf.map { .text($0.value) }
        value[Stored.expiresAt.rawValue] = .number(JSONNumber(Int(expiresAt.timeIntervalSince1970)))
        return JSONValue.object(value).json
    }

    /// Nil when it belongs to another server, or when another version of the app has written it in another form.
    fileprivate init?(stored data: Data, for endpoint: Endpoint) {
        guard let value = try? JSONValue(json: data), value[Stored.endpoint].text == endpoint.address,
            let account = try? Account(value[Stored.account]), let access = try? value.needed(Stored.access),
            let expiresAt = value[Stored.expiresAt].int
        else { return nil }
        func secret(_ field: Stored) -> Secret? { value[field].isNull ? nil : Secret(value[field].text) }
        self.init(
            account: account, access: Secret(access), refresh: secret(.refresh), csrf: secret(.csrf),
            expiresAt: Date(timeIntervalSince1970: TimeInterval(expiresAt))
        )
    }
}
