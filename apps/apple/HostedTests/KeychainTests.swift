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

    private func store() -> KeychainSessionStore {
        KeychainSessionStore(plane: .inventory, suite: suite, vault: Keychain(service: suite))
    }

    /// Runs `body` and removes what it has left.
    private func cleaningUp(_ body: () throws -> Void) throws {
        defer {
            UserDefaults().removePersistentDomain(forName: suite)
            try? Keychain(service: suite).clear()
        }
        try body()
    }

    /// The attributes of the only generic password of this test.
    private func attributes() throws -> [String: Any] {
        let query: [CFString: Any] = [
            kSecClass: kSecClassGenericPassword, kSecAttrService: suite, kSecReturnAttributes: true,
            kSecAttrSynchronizable: kSecAttrSynchronizableAny, kSecMatchLimit: kSecMatchLimitAll
        ]
        var found: CFTypeRef?
        try #require(SecItemCopyMatching(query as CFDictionary, &found) == errSecSuccess)
        let items = try #require(found as? [[String: Any]])
        try #require(items.count == 1)
        return items[0]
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

            let accessible = try attributes()[kSecAttrAccessible as String] as? String
            #expect(accessible == kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly as String)
            #expect(try attributes()[kSecAttrSynchronizable as String] as? Bool != true)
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

            // The system removes the settings together with the app, and leaves the Keychain items.
            UserDefaults().removePersistentDomain(forName: suite)
            #expect(try store().read() == nil)

            #expect(SecItemCopyMatching(password as CFDictionary, nil) == errSecItemNotFound)
            #expect(try Keychain(service: suite).read("inventory") == nil)
        }
    }
}
