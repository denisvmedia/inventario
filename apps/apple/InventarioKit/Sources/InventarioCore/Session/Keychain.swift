import Foundation
import Security

/// Small secrets by their names.
protocol Vault: Sendable {
    /// Nil when there is no such secret. An error means that nobody can tell now.
    func read(_ name: String) throws(Failure) -> Data?
    func write(_ data: Data, as name: String) throws(Failure)
    func delete(_ name: String) throws(Failure)
    /// Deletes everything that this app has ever stored.
    func clear() throws(Failure)
}

/// The Keychain items of this app. They are readable after the first unlock of the device and on this device only: an
/// encrypted backup contains them, and only the device it was made on gets them back from it.
struct Keychain: Vault {
    let service: String

    private func query(_ name: String) -> [CFString: Any] {
        [
            kSecClass: kSecClassGenericPassword, kSecAttrService: service, kSecAttrAccount: name,
            kSecAttrSynchronizable: false, kSecUseDataProtectionKeychain: true
        ]
    }

    func read(_ name: String) throws(Failure) -> Data? {
        var query = query(name)
        query[kSecReturnData] = true
        query[kSecMatchLimit] = kSecMatchLimitOne
        var found: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &found)
        if status == errSecItemNotFound { return nil }
        guard status == errSecSuccess, let data = found as? Data else { throw .storage }
        return data
    }

    func write(_ data: Data, as name: String) throws(Failure) {
        let content: [CFString: Any] = [
            kSecValueData: data, kSecAttrAccessible: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        ]
        var status = SecItemAdd(query(name).merging(content) { $1 } as CFDictionary, nil)
        if status == errSecDuplicateItem {
            status = SecItemUpdate(query(name) as CFDictionary, content as CFDictionary)
        }
        guard status == errSecSuccess else { throw .storage }
    }

    func delete(_ name: String) throws(Failure) {
        try Self.delete(query(name))
    }

    func clear() throws(Failure) {
        for kind in [
            kSecClassGenericPassword, kSecClassInternetPassword, kSecClassCertificate, kSecClassKey, kSecClassIdentity
        ] {
            try Self.delete([
                kSecClass: kind, kSecAttrSynchronizable: kSecAttrSynchronizableAny, kSecUseDataProtectionKeychain: true
            ])
        }
    }

    private static func delete(_ query: [CFString: Any]) throws(Failure) {
        let status = SecItemDelete(query as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else { throw .storage }
    }
}
