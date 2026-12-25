import CryptoKit
import Foundation
import Synchronization

/// The folders for what the app keeps on the device about an account. Every feature that writes a file with something
/// of a person in it takes its folder from here, so that nobody else ever reads it and no backup has it.
public final class AccountFolders: Sendable {
    public enum Place: CaseIterable, Sendable {
        /// Stays until the account goes.
        case lasting
        /// The system deletes it when it needs the room.
        case cache
    }

    /// The name of the folder that holds those of all accounts, in each of the two places. Nothing else is in it, and
    /// nothing outside of it is deleted.
    private static let name = "accounts"

    public static let ofThisApp = AccountFolders(lasting: .applicationSupportDirectory, cache: .cachesDirectory)

    private let lasting: URL
    private let cache: URL
    /// What was kept last. Work of an account that is gone can still be under way, and must not bring its folder back.
    private let kept = Mutex<Set<Kept>?>(nil)

    public init(lasting: URL, cache: URL) {
        self.lasting = lasting.appending(path: Self.name, directoryHint: .isDirectory)
        self.cache = cache.appending(path: Self.name, directoryHint: .isDirectory)
    }

    private func root(of place: Place) -> URL {
        switch place {
        case .lasting: lasting
        case .cache: cache
        }
    }

    /// Where a feature has its folder for an account, for a part such as a cache that makes the folder itself. That
    /// part has to stop when the connection of the account closes. `name` is a part of the source code, never of the
    /// data.
    public func location(_ name: String, of owner: DataOwner, in place: Place) -> URL {
        root(of: place).appending(components: Self.folderName(owner.scope), Self.folderName(owner.account), name)
    }

    /// The folder that a feature has for an account. It exists afterwards. Throws when the account is no longer signed
    /// in.
    public func folder(_ name: String, of owner: DataOwner, in place: Place) throws(Failure) -> URL {
        try kept.withLock { kept throws(Failure) in
            guard kept?.allows(owner) ?? true else { throw .storage }
            let folder = location(name, of: owner, in: place)
            do {
                try Self.exclude(root(of: place))
                try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            } catch {
                throw .storage
            }
            return folder
        }
    }

    /// Deletes the folders of all others. A folder that cannot be deleted does not save the next one, and the error
    /// comes at the end.
    public func keepOnly(_ kept: Set<Kept>) throws(Failure) {
        try self.kept.withLock { current throws(Failure) in
            current = kept
            let scopes = Set(kept.compactMap { if case .scope(let scope) = $0 { Self.folderName(scope) } else { nil } })
            let owners = kept.compactMap { if case .account(let owner) = $0 { owner } else { nil } }
            let accounts = Dictionary(grouping: owners) { Self.folderName($0.scope) }
                .mapValues { Set($0.map { Self.folderName($0.account) }) }
            var isComplete = true
            for root in Place.allCases.map(root) {
                for scope in Self.content(of: root) where !scopes.contains(scope.lastPathComponent) {
                    if let stay = accounts[scope.lastPathComponent] {
                        for account in Self.content(of: scope) where !stay.contains(account.lastPathComponent) {
                            isComplete = Self.remove(account) && isComplete
                        }
                    } else {
                        isComplete = Self.remove(scope) && isComplete
                    }
                }
            }
            if !isComplete { throw .storage }
        }
    }

    /// Creates the root with its mark. The mark counts for everything below, and it is there before the first file.
    private static func exclude(_ root: URL) throws {
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        guard try root.resourceValues(forKeys: [.isExcludedFromBackupKey]).isExcludedFromBackup != true else { return }
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        var root = root
        try root.setResourceValues(values)
    }

    private static func content(of folder: URL) -> [URL] {
        (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
    }

    private static func remove(_ url: URL) -> Bool {
        (try? FileManager.default.removeItem(at: url)) != nil
    }

    /// The name of the folder for an id. An id comes from a server, which could send "../..", and two ids that differ
    /// in the case of a letter would be one folder on some file systems.
    private static func folderName(_ id: String) -> String {
        SHA256.hash(data: Data(id.utf8)).map { String(format: "%02x", $0) }.joined()
    }
}

extension Set<Kept> {
    fileprivate func allows(_ owner: DataOwner) -> Bool {
        contains(.account(owner)) || contains(.scope(owner.scope))
    }
}
