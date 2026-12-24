import Foundation
import Synchronization
import Testing

@testable import InventarioCore

/// The rules of the store with a vault in memory. `HostedTests/` runs it with the Keychain of a simulator.
struct KeychainSessionStoreTests {
    private let suite = "core-tests-\(UUID().uuidString)"
    private let vault = TestVault()

    private var settings: UserDefaults {
        get throws { try #require(UserDefaults(suiteName: suite)) }
    }

    private func store(_ plane: Plane = .inventory) -> KeychainSessionStore {
        KeychainSessionStore(plane: plane, suite: suite, vault: vault)
    }

    /// Runs `body` and removes the settings that it has left.
    private func withSettings(_ body: () throws -> Void) throws {
        defer { UserDefaults().removePersistentDomain(forName: suite) }
        try body()
    }

    private func saved(_ address: String = "https://example.org", session: Session? = nil) throws -> SavedConnection {
        SavedConnection(endpoint: try Endpoint(address), scope: "scope", session: session)
    }

    /// The Keychain keeps whole seconds.
    private let session = Session(
        account: Account(id: "1", name: "Person", email: "person@example.org", role: "support"), access: Secret("a\"1"),
        refresh: Secret("r1"), csrf: Secret("c1"), expiresAt: Date(timeIntervalSince1970: 1_900_000_000)
    )

    @Test
    func whatWasWrittenIsRead() throws {
        try withSettings {
            #expect(try store().read() == nil)

            let value = try saved("https://example.org:8443/proxy", session: session)
            try store().write(value)
            #expect(try store().read() == value)

            let borrowed = Session(
                account: session.account, access: session.access, refresh: nil, csrf: nil, expiresAt: session.expiresAt
            )
            try store().write(saved(session: borrowed))
            #expect(try store().read() == (try saved(session: borrowed)))

            try store().write(saved())
            #expect(try store().read() == (try saved()))
            #expect(vault.names.isEmpty)
        }
    }

    @Test
    func aSessionWithoutAnEndCanBeStored() throws {
        try withSettings {
            let endpoint = try Endpoint("https://example.org")
            let response = try #require(HTTPURLResponse(
                url: endpoint.site(["login"]), statusCode: 200, httpVersion: nil,
                headerFields: ["Set-Cookie": "refresh_token=x"]
            ))
            let answer: JSONValue = [
                "access_token": "a", "expires_in": .number(JSONNumber(Int.max)), "user": ["id": "1"]
            ]
            let session = try Session(answer, response, on: .inventory, of: endpoint, now: .now)

            try store().write(SavedConnection(endpoint: endpoint, scope: "scope", session: session))

            #expect(try store().read()?.session?.access == session.access)
        }
    }

    @Test
    func noSecretIsInTheSettings() throws {
        try withSettings {
            try store().write(saved(session: session))

            let content = "\(try settings.persistentDomain(forName: suite) ?? [:])"
            #expect(content.contains("https://example.org"))
            for secret in ["a\"1", "r1", "c1", "person@example.org"] { #expect(!content.contains(secret)) }
        }
    }

    @Test
    func aStoredSessionIsReadOnlyForItsServer() throws {
        try withSettings {
            try store().write(saved(session: session))

            for server in ["https://other.org", "https://example.org:8443", "https://example.org/proxy"] {
                let address = server + "/api/v1"
                try settings.set(address, forKey: "connection.inventory.endpoint")
                let read = try #require(try store().read())
                #expect(read.endpoint.address == address)
                #expect(read.session == nil)
            }
        }
    }

    @Test
    func thePlanesAreApart() throws {
        try withSettings {
            try store().write(saved(session: session))
            #expect(try store(.operator).read() == nil)

            try store(.operator).write(saved("https://admin.example.org"))
            #expect(try store().read() == (try saved(session: session)))
        }
    }

    @Test
    func theFirstLaunchAfterAnInstallationDeletesWhatIsLeftInTheKeychain() throws {
        try withSettings {
            try store().write(saved(session: session))
            try vault.write(Data("other".utf8), as: "something else")
            // Removing an app removes its settings and leaves its Keychain items.
            UserDefaults().removePersistentDomain(forName: suite)

            #expect(try store().read() == nil)
            #expect(vault.names.isEmpty)

            try store().write(saved(session: session))
            #expect(try store().read()?.session == session)
        }
    }

    /// Before the first unlock of the device the settings look empty and the Keychain is closed.
    @Test
    func aLockedDeviceIsNotTakenForANewInstallation() throws {
        try withSettings {
            try store().write(saved(session: session))
            let content = try settings.persistentDomain(forName: suite) ?? [:]
            UserDefaults().removePersistentDomain(forName: suite)
            vault.set(.locked)

            #expect(throws: Failure.storage) { try store().read() }
            #expect(vault.names == ["inventory"])

            vault.set(.open)
            try settings.setPersistentDomain(content, forName: suite)
            #expect(try store().read()?.session == session)
        }
    }

    @Test
    func aClosedKeychainIsNotAnEmptyOne() throws {
        try withSettings {
            try store().write(saved(session: session))
            vault.set(.locked)

            #expect(throws: Failure.storage) { try store().read() }
        }
    }

    /// The old session goes first, so an error never leaves it with the new address, and never signs anybody in
    /// again.
    @Test
    func aServerChangeThatFailsLeavesTheOldServer() throws {
        try withSettings {
            try store().write(saved(session: session))
            vault.set(.broken)

            #expect(throws: Failure.storage) { try store().write(saved("https://other.org")) }

            vault.set(.open)
            #expect(try store().read() == (try saved(session: session)))
        }
    }

    @Test(arguments: ["", "{", "{}", #"{"endpoint":"https://example.org/api/v1","account":{"id":"1"}}"#])
    func anItemInAnotherFormIsNoSession(content: String) throws {
        try withSettings {
            try store().write(saved(session: session))
            try vault.write(Data(content.utf8), as: "inventory")

            #expect(try store().read() == (try saved()))
        }
    }
}

private final class TestVault: Vault {
    enum Condition {
        case open
        /// The device was not unlocked yet. Nobody needs a key to delete an item.
        case locked
        case broken
    }

    private let state = Mutex<(items: [String: Data], condition: Condition)>(([:], .open))

    var names: [String] { state.withLock { $0.items.keys.sorted() } }

    func set(_ condition: Condition) {
        state.withLock { $0.condition = condition }
    }

    private func use<Result: Sendable>(
        in conditions: Set<Condition>, _ body: (inout [String: Data]) -> Result
    ) throws(Failure) -> Result {
        let result = state.withLock { conditions.contains($0.condition) ? body(&$0.items) : nil }
        guard let result else { throw .storage }
        return result
    }

    func read(_ name: String) throws(Failure) -> Data? { try use(in: [.open]) { $0[name] } }
    func write(_ data: Data, as name: String) throws(Failure) { try use(in: [.open]) { $0[name] = data } }
    func delete(_ name: String) throws(Failure) { try use(in: [.open, .locked]) { $0[name] = nil } }
    func clear() throws(Failure) { try use(in: [.open, .locked]) { $0 = [:] } }
}
