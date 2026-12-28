import Foundation
import Security
import Testing

@testable import InventarioCore

/// Runs inside the app. The Keychain refuses a simulator build that has no entitlements.
///
/// One test runs after the other, because one of them deletes every item of the app.
@Suite(.serialized)
struct KeychainTests {
    private let suite = "KeychainTests-\(UUID().uuidString)"

    private let session = Session(
        account: Account(id: "1", name: "Person", email: "person@example.org"), access: Secret("access"),
        refresh: Secret("refresh"), csrf: Secret("csrf"), expiresAt: Date(timeIntervalSince1970: 1_900_000_000)
    )

    private var installation: Installation {
        Installation(mark: .applicationSupportDirectory.appending(path: suite))
    }

    private func store() -> KeychainSessionStore {
        KeychainSessionStore(plane: .inventory, installation: installation, vault: Keychain(service: suite))
    }

    /// Runs `body` and removes what it has left.
    private func cleaningUp(_ body: () throws -> Void) throws {
        defer {
            try? FileManager.default.removeItem(at: installation.mark)
            try? Keychain(service: suite).clear()
        }
        try body()
    }

    /// The attributes of the generic passwords of this test.
    private func items() throws -> [[String: Any]] {
        let query: [CFString: Any] = [
            kSecClass: kSecClassGenericPassword, kSecAttrService: suite, kSecReturnAttributes: true,
            kSecAttrSynchronizable: kSecAttrSynchronizableAny, kSecMatchLimit: kSecMatchLimitAll
        ]
        var found: CFTypeRef?
        try #require(SecItemCopyMatching(query as CFDictionary, &found) == errSecSuccess)
        return try #require(found as? [[String: Any]])
    }

    /// Whether no other device ever gets them.
    private func seeStayHere(_ items: [[String: Any]]) {
        for item in items {
            let accessible = item[kSecAttrAccessible as String] as? String
            #expect(accessible == kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly as String)
            #expect(item[kSecAttrSynchronizable as String] as? Bool != true)
        }
    }

    @Test
    func storesReadsAndDeletesAnItem() throws {
        let vault = Keychain(service: suite)
        #expect(try vault.read("item") == nil)

        try vault.write(Data("value".utf8), as: "item")
        #expect(try vault.read("item") == Data("value".utf8))
        try vault.write(Data("other".utf8), as: "item")
        #expect(try vault.read("item") == Data("other".utf8))

        try vault.delete("item")
        #expect(try vault.read("item") == nil)
        try vault.delete("item")
    }

    @Test
    func aSessionStaysOnThisDevice() throws {
        try cleaningUp {
            let saved = SavedConnection(endpoint: try Endpoint("https://example.org"), scope: "scope", session: session)
            try store().write(saved)
            #expect(try store().read() == saved)

            #expect(try items().count == 1)
            seeStayHere(try items())
        }
    }

    @Test
    func theLockStaysOnThisDeviceAndGoesWithTheApp() throws {
        try cleaningUp {
            let store = LockStore(installation: installation, vault: Keychain(service: suite))
            var lock = AppLock(store)
            try lock.choose("2580")
            #expect(try items().count == 2)
            seeStayHere(try items())

            lock = AppLock(store)
            #expect(lock.isLocked)
            #expect(lock.check("1379") == .wrong)
            #expect(lock.check("2580") == .right)

            // The system removes the files together with the app, and leaves the Keychain items.
            try FileManager.default.removeItem(at: installation.mark)
            #expect(!AppLock(store).isLocked)
        }
    }

    @Test
    func theFirstLaunchAfterAnInstallationDeletesEveryItem() throws {
        try cleaningUp {
            try store().write(
                SavedConnection(endpoint: try Endpoint("https://example.org"), scope: "scope", session: session)
            )
            let password: [CFString: Any] = [
                kSecClass: kSecClassInternetPassword, kSecAttrServer: suite, kSecAttrAccount: "person"
            ]
            let new = password.merging([kSecValueData: Data("value".utf8)]) { $1 }
            try #require(SecItemAdd(new as CFDictionary, nil) == errSecSuccess)

            // The system removes the files together with the app, and leaves the Keychain items.
            try FileManager.default.removeItem(at: installation.mark)
            #expect(try store().read() == nil)

            #expect(SecItemCopyMatching(password as CFDictionary, nil) == errSecItemNotFound)
            #expect(try Keychain(service: suite).read("inventory") == nil)
        }
    }

    /// A simulator does not tell how a file is protected, so this is only about the backup.
    @Test
    func theMarkOfTheInstallationIsInNoBackup() throws {
        try cleaningUp {
            try installation.setMark()

            let values = try installation.mark.resourceValues(forKeys: [.isExcludedFromBackupKey])
            #expect(values.isExcludedFromBackup == true)
        }
    }

    /// Two of them would send the same token.
    @Test
    func anAppHasOneSetOfConnectionsForEachPlane() {
        let client = AppClient(device: .iPhone)
        let connections = Connections.stored(on: .inventory, client: client)

        #expect(Connections.stored(on: .inventory, client: client) === connections)
        #expect(Connections.stored(on: .operator, client: client) !== connections)
    }

    @Test
    func aTestCanMakeTheAppNew() throws {
        if try !Installation.ofThisApp.isMarked() { try Installation.ofThisApp.setMark() }

        Connections.forgetInstallation()

        #expect(try !Installation.ofThisApp.isMarked())
    }
}
