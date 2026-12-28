import CryptoKit
import Foundation

/// Keeps the lock and its key in two items of the Keychain. Both stay on this device.
public struct LockStore: Sendable {
    private enum Item: String {
        case lock, key
    }

    public static let ofThisApp = LockStore()

    private let installation: Installation
    private let vault: any Vault

    init(installation: Installation = .ofThisApp, vault: any Vault = Keychain(service: "inventario.lock")) {
        self.installation = installation
        self.vault = vault
    }

    /// Nil when there is no lock. An error means that nobody can tell now.
    func read() throws(Failure) -> LockState? {
        try installation.clearIfNew(vault)
        guard let data = try vault.read(Item.lock.rawValue) else { return nil }
        guard let state = try? JSONDecoder().decode(LockState.self, from: data) else { throw .storage }
        return state
    }

    func write(_ state: LockState) throws(Failure) {
        guard let data = try? JSONEncoder().encode(state) else { throw .storage }
        try vault.write(data, as: Item.lock.rawValue)
    }

    /// The key goes last. Without the lock it is of no use to anybody.
    func remove() throws(Failure) {
        try vault.delete(Item.lock.rawValue)
        try? vault.delete(Item.key.rawValue)
    }

    // MARK: The key

    func makeKey() throws(Failure) {
        guard try vault.read(Item.key.rawValue) == nil else { return }
        try vault.write(SymmetricKey(size: .bits256).withUnsafeBytes { Data($0) }, as: Item.key.rawValue)
    }

    /// What shows that somebody knows the PIN. A key that is missing is an error, and no reason to make another one.
    func proof(of pin: String, salt: Data) throws(Failure) -> HMAC<SHA256>.MAC {
        guard let key = try vault.read(Item.key.rawValue), !key.isEmpty else { throw .storage }
        return HMAC<SHA256>.authenticationCode(for: salt + Data(pin.utf8), using: SymmetricKey(data: key))
    }
}
