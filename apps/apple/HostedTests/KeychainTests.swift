import Foundation
import Security
import Testing

/// Runs inside the app. The Keychain refuses a simulator build that has no entitlements.
struct KeychainTests {
    @Test
    func storesReadsAndDeletesAnItem() throws {
        let item: [CFString: Any] = [
            kSecClass: kSecClassGenericPassword,
            kSecAttrService: "KeychainTests",
            kSecAttrAccount: UUID().uuidString
        ]
        let value = Data("value".utf8)

        let new = item.merging([kSecValueData: value]) { $1 }
        try #require(SecItemAdd(new as CFDictionary, nil) == errSecSuccess)

        var stored: CFTypeRef?
        let query = item.merging([kSecReturnData: true]) { $1 }
        #expect(SecItemCopyMatching(query as CFDictionary, &stored) == errSecSuccess)
        #expect(stored as? Data == value)

        #expect(SecItemDelete(item as CFDictionary) == errSecSuccess)
        #expect(SecItemCopyMatching(query as CFDictionary, nil) == errSecItemNotFound)
    }
}
