import Foundation
import Synchronization

/// The files of a cache, all in one folder. A download is a hidden file, and it gets its name when it is checked. The
/// system may delete the folder at any time while the app does not run.
final class FileStore: Sendable {
    struct Entry: Sendable {
        let name: String
        let bytes: Int
        let lastUse: Date

        fileprivate var isDraft: Bool { name.hasPrefix(".") }
    }

    /// Nobody has written to such a draft for a while, so the app has ended before it was complete.
    private static let deadDraft: TimeInterval = 3600
    /// Whoever has got a file can still be about to open it for so long.
    private static let opening: TimeInterval = 30

    let folder: URL
    /// Held while a file is looked up and noted as used, and while one is deleted.
    private let uses = Mutex(())
    /// Counts how often a full disk has cost files.
    private let clearings = Mutex(0)

    init(folder: URL) {
        self.folder = folder
    }

    /// The place of a file, whether it is there or not.
    func url(_ name: String) -> URL { folder.appending(path: name) }

    func has(_ name: String) -> Bool { FileManager.default.fileExists(atPath: url(name).path(percentEncoded: false)) }

    func remove(_ name: String) { try? FileManager.default.removeItem(at: url(name)) }

    /// Whether the file is there. It is then noted as used, so that it stays longer.
    func use(_ name: String) -> Bool {
        uses.withLock { _ in
            let path = url(name).path(percentEncoded: false)
            return (try? FileManager.default.setAttributes([.modificationDate: Date()], ofItemAtPath: path)) != nil
        }
    }

    /// Nil when there is no such file.
    static func bytes(of file: URL) -> Int? { attributes(of: file)?[.size] as? Int }

    private static func attributes(of file: URL) -> [FileAttributeKey: Any]? {
        try? FileManager.default.attributesOfItem(atPath: file.path(percentEncoded: false))
    }

    // MARK: Storing

    /// Stores what `write` puts into the file that it gets. False when `write` does not want it stored, or when it is
    /// empty.
    ///
    /// `check` runs before the folder is made. It ends with an error when nobody may make it any more, because the
    /// account has signed out and its data is gone.
    ///
    /// A full disk is `Failure.storage`. Then other files make room, and there is a second try. They can always be
    /// downloaded again.
    func store(
        _ name: String, after check: @Sendable () async throws -> Void = {},
        _ write: @Sendable (URL) async throws -> Bool
    ) async throws -> Bool {
        let before = clearings.withLock { $0 }
        do {
            return try await attempt(name, check, write)
        } catch Failure.storage {
            // Nothing to delete can also mean that the folder is gone, together with the other data of the account.
            guard makeRoom(since: before) else { throw Failure.storage }
            return try await attempt(name, check, write)
        }
    }

    /// The folder is made before `write` and not after it, so that a late download does not bring it back.
    private func attempt(
        _ name: String, _ check: @Sendable () async throws -> Void, _ write: @Sendable (URL) async throws -> Bool
    ) async throws -> Bool {
        try await check()
        try makeFolder()
        let draft = folder.appending(path: ".\(UUID().uuidString).part")
        defer { try? FileManager.default.removeItem(at: draft) }
        guard try await write(draft) else { return false }
        guard let bytes = Self.bytes(of: draft) else { throw Failure.storage }
        guard bytes > 0 else { return false }
        guard rename(draft.path(percentEncoded: false), url(name).path(percentEncoded: false)) == 0 else {
            throw Failure.storage
        }
        return true
    }

    private func makeFolder() throws(Failure) {
        let files = FileManager.default
        guard !files.fileExists(atPath: folder.path(percentEncoded: false)) else { return }
        do {
            try files.createDirectory(at: folder, withIntermediateDirectories: true)
            var (folder, values) = (folder, URLResourceValues())
            values.isExcludedFromBackup = true
            try folder.setResourceValues(values)
        } catch {
            throw .storage
        }
    }

    // MARK: Deleting

    /// Keeps the files that were used last, as many as have at most `limit` bytes together, and deletes the others and
    /// what is left of downloads that the end of the app has cut off. False when nothing was deleted.
    @discardableResult
    func trim(to limit: Int) -> Bool { trim(contents(), to: limit) }

    /// `files` is what the folder had a moment ago. A file that somebody has used since then stays.
    @discardableResult
    func trim(_ files: [Entry], to limit: Int) -> Bool {
        var (total, deletes) = (0, false)
        for file in files.sorted(by: { $0.lastUse > $1.lastUse }) {
            if file.isDraft {
                if delete(file.name, unusedFor: Self.deadDraft) { deletes = true }
            } else if total + file.bytes <= limit {
                total += file.bytes
            } else if delete(file.name, unusedFor: Self.opening) {
                // Its bytes do not count, or one large file would take all the older ones with it.
                deletes = true
            }
        }
        return deletes
    }

    /// Frees half of the bytes that the complete files take. When another download has done that since `before`, there
    /// is room already. False when there was nothing to delete.
    private func makeRoom(since before: Int) -> Bool {
        clearings.withLock { count in
            guard count == before else { return true }
            let files = contents()
            let bytes = files.reduce(0) { $0 + ($1.isDraft ? 0 : $1.bytes) }
            guard trim(files, to: bytes / 2) else { return false }
            count += 1
            return true
        }
    }

    /// Reads the time of the last use again, because the list of the files can be older.
    private func delete(_ name: String, unusedFor time: TimeInterval) -> Bool {
        uses.withLock { _ in
            guard let lastUse = Self.attributes(of: url(name))?[.modificationDate] as? Date else { return false }
            // A time in the future comes from a clock that was changed.
            guard abs(lastUse.timeIntervalSinceNow) > time else { return false }
            remove(name)
            return true
        }
    }

    /// The files in the folder, and the drafts.
    func contents() -> [Entry] {
        let keys: Set<URLResourceKey> = [.fileSizeKey, .contentModificationDateKey]
        let files = try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: Array(keys))
        return (files ?? []).compactMap { file in
            guard let values = try? file.resourceValues(forKeys: keys) else { return nil }
            return Entry(
                name: file.lastPathComponent, bytes: values.fileSize ?? 0,
                lastUse: values.contentModificationDate ?? .distantPast
            )
        }
    }
}
