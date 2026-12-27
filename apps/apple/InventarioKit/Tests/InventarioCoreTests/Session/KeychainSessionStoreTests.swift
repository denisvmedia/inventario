import Foundation
import Synchronization
import Testing

@testable import InventarioCore

/// The rules of the store with a vault in memory. `HostedTests/` runs it with the Keychain of a simulator.
struct KeychainSessionStoreTests {
    private let folder: Folder
    private let vault = TestVault()

    /// The Keychain keeps whole seconds.
    private let session = Session(
        account: Account(id: "1", name: "Person", email: "person@example.org", role: "support"), access: Secret("a\"1"),
        refresh: Secret("r1"), csrf: Secret("c1"), expiresAt: Date(timeIntervalSince1970: 1_900_000_000)
    )

    init() throws {
        folder = try Folder()
    }

    private func store(_ plane: Plane = .inventory) -> KeychainSessionStore {
        KeychainSessionStore(plane: plane, installation: Installation(mark: folder.file("mark")), vault: vault)
    }

    private func saved(
        _ address: String = "https://example.org", session: Session? = nil, hasEnded: Bool = false
    ) throws -> SavedConnection {
        SavedConnection(endpoint: try Endpoint(address), scope: "scope", session: session, hasEnded: hasEnded)
    }

    private func setAccess(_ permissions: Int) throws {
        try FileManager.default.setAttributes([.posixPermissions: permissions], ofItemAtPath: folder.url.path())
    }

    // MARK: Values

    @Test
    func whatWasWrittenIsRead() throws {
        #expect(try store().read() == nil)

        let value = try saved("https://example.org:8443/proxy", session: session)
        try store().write(value)
        #expect(try store().read() == value)

        let borrowed = Session(
            account: session.account, access: session.access, refresh: nil, csrf: nil, expiresAt: session.expiresAt
        )
        try store().write(saved(session: borrowed))
        #expect(try store().read() == (try saved(session: borrowed)))

        try store().write(saved(hasEnded: true))
        #expect(try store().read() == (try saved(hasEnded: true)))

        try store().write(saved())
        #expect(try store().read() == (try saved()))
        #expect(try !vault.text("inventory").contains("a\\\"1"))

        try store().clear()
        #expect(try store().read() == nil)
    }

    @Test
    func aSessionWithoutAnEndCanBeStored() throws {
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

    @Test
    func thePlanesAreApart() throws {
        try store().write(saved(session: session))
        #expect(try store(.operator).read() == nil)

        try store(.operator).write(saved("https://admin.example.org"))
        #expect(try store().read() == (try saved(session: session)))
        try store(.operator).clear()
        #expect(try store().read() == (try saved(session: session)))
    }

    @Test
    func aWriteThatFailsLeavesTheOldValue() throws {
        try store().write(saved(session: session))
        vault.set(.locked)

        #expect(throws: Failure.storage) { try store().write(saved("https://other.org")) }

        vault.set(.open)
        #expect(try store().read() == (try saved(session: session)))
    }

    // MARK: Items that cannot be read

    /// The device was not unlocked yet.
    @Test
    func aClosedKeychainIsNotAnEmptyOne() throws {
        try store().write(saved(session: session))
        vault.set(.locked)

        #expect(throws: Failure.storage) { try store().read() }

        vault.set(.open)
        #expect(try store().read() == (try saved(session: session)))
    }

    @Test(arguments: ["", "{", "{}", #"{"endpoint":"https://example.org"}"#, #"{"endpoint":"?","scope":"1"}"#])
    func anItemInAnotherFormIsNotAnAppWithoutAServer(content: String) throws {
        try store().write(saved())
        try vault.write(Data(content.utf8), as: "inventory")

        #expect(throws: Failure.storage) { try store().read() }

        try store().clear()
        #expect(try store().read() == nil)
    }

    @Test(arguments: ["1", "{}", #"{"account":{"id":"1"}}"#, #"{"account":{"id":"1"},"access":"a"}"#])
    func aSessionInAnotherFormKeepsTheServerAndHasEnded(content: String) throws {
        try store().write(saved())
        let item = #"{"endpoint":"https://example.org/api/v1","scope":"scope","session":\#(content)}"#
        try vault.write(Data(item.utf8), as: "inventory")

        #expect(try store().read() == (try saved(hasEnded: true)))
    }

    @Test
    func theStoreOfAnOperatorErasesASessionInAnotherForm() throws {
        try store(.operator).write(saved())
        let item = #"{"endpoint":"https://example.org/api/v1","scope":"scope","session":{"access":"token"}}"#
        try vault.write(Data(item.utf8), as: "operator")

        #expect(try OperatorStore(store(.operator)).read() == (try saved(hasEnded: true)))

        #expect(try !vault.text("operator").contains("token"))
    }

    @Test(arguments: [#","session":null"#, "", #","hasEnded":1"#])
    func anItemWithoutASessionTellsNothingAboutItsEnd(rest: String) throws {
        try store().write(saved())
        let item = #"{"endpoint":"https://example.org/api/v1","scope":"scope"\#(rest)}"#
        try vault.write(Data(item.utf8), as: "inventory")

        #expect(try store().read() == (try saved()))
    }

    // MARK: The first launch

    @Test
    func theFirstLaunchAfterAnInstallationDeletesWhatIsLeftInTheKeychain() throws {
        try store().write(saved(session: session))
        try vault.write(Data("other".utf8), as: "something else")
        // The mark goes with the app, and a restored backup does not have it.
        try FileManager.default.removeItem(at: folder.file("mark"))

        #expect(try store().read() == nil)
        #expect(vault.names.isEmpty)

        try store().write(saved(session: session))
        #expect(try store(.operator).read() == nil)
        #expect(try store().read()?.session == session)
    }

    @Test
    func aMarkThatCannotBeCheckedDeletesNothing() throws {
        try store().write(saved(session: session))
        try setAccess(0)
        defer { try? setAccess(0o700) }

        #expect(throws: Failure.storage) { try store().read() }
        #expect(throws: Failure.storage) { try store().write(saved("https://other.org")) }
        #expect(vault.names == ["inventory"])

        try setAccess(0o700)
        #expect(try store().read() == (try saved(session: session)))
    }

    @Test
    func aDeletionThatFailsIsDoneByTheNextCall() throws {
        try vault.write(Data("old".utf8), as: "inventory")
        vault.set(.broken)

        #expect(throws: Failure.storage) { try store().read() }
        #expect(throws: Failure.storage) { try store().write(saved()) }
        #expect(try folder.names.isEmpty)

        vault.set(.open)
        #expect(try store().read() == nil)
        #expect(vault.names.isEmpty)
        #expect(try folder.names == ["mark"])
    }

    /// Without the mark the next launch would delete the session.
    @Test
    func nothingIsStoredUntilTheMarkIsSet() throws {
        try setAccess(0o500)
        defer { try? setAccess(0o700) }

        #expect(throws: Failure.storage) { try store().write(saved(session: session)) }
        #expect(vault.names.isEmpty)

        try setAccess(0o700)
        try store().write(saved(session: session))
        #expect(try store().read() == (try saved(session: session)))
    }

    /// A person can forget an item although nobody can tell whether the app is new.
    @Test
    func clearingNeedsNoMark() throws {
        try store().write(saved(session: session))
        try setAccess(0)
        defer { try? setAccess(0o700) }

        try store().clear()

        #expect(vault.names.isEmpty)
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

    func text(_ name: String) throws -> String {
        try #require(state.withLock { $0.items[name] }.flatMap { String(bytes: $0, encoding: .utf8) })
    }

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
