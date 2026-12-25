import Foundation

/// The files of a cache, all in one folder. A file has its name only when it is complete. The system may delete the
/// folder at any time while the app does not run.
struct FileStore: Sendable {
    /// Nobody has written to such a draft for a while, so the app has ended before it was complete.
    private static let deadDraft: TimeInterval = 3600

    let folder: URL

    /// The place of a file, whether it is there or not.
    func url(_ name: String) -> URL { folder.appending(path: name) }

    func has(_ name: String) -> Bool { FileManager.default.fileExists(atPath: url(name).path(percentEncoded: false)) }

    func remove(_ name: String) { try? FileManager.default.removeItem(at: url(name)) }

    /// Notes that a file is used, so that it stays longer.
    func touch(_ name: String) {
        try? FileManager.default.setAttributes(
            [.modificationDate: Date()], ofItemAtPath: url(name).path(percentEncoded: false)
        )
    }

    /// Stores what `write` puts into the file that it gets. False when `write` does not want it stored, or when it is
    /// empty.
    ///
    /// A full disk is `Failure.storage`. Then the older half of the files makes room, and there is a second try. They
    /// can always be downloaded again.
    func store(_ name: String, _ write: @Sendable (URL) async throws -> Bool) async throws -> Bool {
        do {
            return try await attempt(name, write)
        } catch Failure.storage {
            // Nothing to delete can also mean that the folder is gone, together with the other data of the account.
            // The folder may not come back then.
            guard trim(to: contents().reduce(0) { $0 + $1.bytes } / 2) else { throw Failure.storage }
            return try await attempt(name, write)
        }
    }

    /// The folder is made before `write` and not after it, for the same reason.
    private func attempt(_ name: String, _ write: @Sendable (URL) async throws -> Bool) async throws -> Bool {
        try makeFolder()
        let draft = folder.appending(path: ".\(UUID().uuidString).part")
        defer { try? FileManager.default.removeItem(at: draft) }
        guard try await write(draft) else { return false }
        guard let bytes = try? draft.resourceValues(forKeys: [.fileSizeKey]).fileSize else { throw Failure.storage }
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

    /// Deletes the files that were used longest ago, until the others have at most `limit` bytes together. It also
    /// deletes what is left of downloads that the end of the app has cut off. False when all files stay.
    @discardableResult
    func trim(to limit: Int) -> Bool {
        var (total, deletes) = (0, false)
        for file in contents().sorted(by: { $0.lastUse > $1.lastUse }) {
            if file.isDraft {
                if file.lastUse.timeIntervalSinceNow < -Self.deadDraft { remove(file.name) }
                continue
            }
            total += file.bytes
            if total > limit {
                remove(file.name)
                deletes = true
            }
        }
        return deletes
    }

    private struct Entry {
        let name: String
        let bytes: Int
        let lastUse: Date

        var isDraft: Bool { name.hasPrefix(".") }
    }

    private func contents() -> [Entry] {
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
