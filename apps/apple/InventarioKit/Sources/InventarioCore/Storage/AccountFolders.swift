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
    /// Next to the folders of the scopes, for what is about to be deleted. No checksum has this name.
    private static let removed = "removed"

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

    /// The folders of this name that exist, those of all accounts. Whose they are is not in their address. Throws when
    /// the device does not let the app look, for example before its first unlock.
    func existing(_ name: String, in place: Place) throws -> [URL] {
        let files = FileManager.default
        func content(of folder: URL) throws -> [URL] {
            do {
                return try files.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)
            } catch CocoaError.fileReadNoSuchFile {
                return []
            }
        }
        return try content(of: root(of: place)).filter { $0.lastPathComponent != Self.removed }
            .flatMap(content).map { $0.appending(path: name, directoryHint: .isDirectory) }
            .filter { files.fileExists(atPath: $0.path(percentEncoded: false)) }
    }

    /// Deletes the folders of all others. A folder that cannot be deleted does not save the next one, and the error
    /// comes at the end.
    ///
    /// The deletion of many files takes a while, and the first screen of the next account waits for the lock. So the
    /// folders only change their place under the lock.
    public func keepOnly(_ kept: Set<Kept>) throws(Failure) {
        let isMoved = self.kept.withLock { current in
            current = kept
            var isComplete = true
            for root in Place.allCases.map(root) {
                for folder in Self.others(in: root, than: kept) {
                    isComplete = Self.setAside(folder, in: root) && isComplete
                }
            }
            return isComplete
        }
        let isDeleted = deleteRemoved()
        if !(isMoved && isDeleted) { throw .storage }
    }

    /// Deletes what a call of `keepOnly` has left, for example because the app has ended. Returns whether nothing is
    /// left now.
    @discardableResult
    func deleteRemoved() -> Bool {
        var isComplete = true
        for folder in Place.allCases.flatMap({ Self.content(of: root(of: $0).appending(path: Self.removed)) }) {
            isComplete = (try? FileManager.default.removeItem(at: folder)) != nil && isComplete
        }
        return isComplete
    }

    /// The folders of the scopes and accounts that do not stay.
    private static func others(in root: URL, than kept: Set<Kept>) -> [URL] {
        let scopes = Set(kept.compactMap { if case .scope(let scope) = $0 { folderName(scope) } else { nil } })
        let owners = kept.compactMap { if case .account(let owner) = $0 { owner } else { nil } }
        let accounts = Dictionary(grouping: owners) { folderName($0.scope) }
            .mapValues { Set($0.map { folderName($0.account) }) }
        return content(of: root)
            .filter { $0.lastPathComponent != removed && !scopes.contains($0.lastPathComponent) }
            .flatMap { scope in
                guard let stay = accounts[scope.lastPathComponent] else { return [scope] }
                return content(of: scope).filter { !stay.contains($0.lastPathComponent) }
            }
    }

    private static func setAside(_ folder: URL, in root: URL) -> Bool {
        let removed = root.appending(path: removed, directoryHint: .isDirectory)
        do {
            try FileManager.default.createDirectory(at: removed, withIntermediateDirectories: true)
            try FileManager.default.moveItem(at: folder, to: removed.appending(path: UUID().uuidString))
            return true
        } catch {
            return false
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

    /// The name of the folder for an id. An id comes from a server, which could send "../..", and two ids that differ
    /// in the case of a letter would be one folder on some file systems.
    private static func folderName(_ id: String) -> String {
        SHA256.hash(data: Data(id.utf8)).map { String(format: "%02x", $0) }.joined()
    }
}

extension Set<Kept> {
    func allows(_ owner: DataOwner) -> Bool {
        contains(.account(owner)) || contains(.scope(owner.scope))
    }
}
