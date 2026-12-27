import Foundation

/// What the device remembers about an upload when the app has ended.
struct UploadRecord: Sendable, Equatable, Codable, Identifiable {
    let id: UUID
    /// Counts the uploads. An earlier one has a smaller number.
    let number: Int
    let target: UploadTarget
    let title: String
    let mimeType: String
    let isDocument: Bool
    /// The id of the file on the server, from the moment that the server has it.
    var sent: String?
    /// When the file started to leave the device for the first time. From then on the server can have it.
    var tried: Date?
}

/// The uploads on the disk. Each is a record and an asset, which is the file itself. The assets of an account are in a
/// folder of this account, and the records are next to them.
///
/// A copy that is not complete has a name of its own. The record comes after the copy and before the asset gets its
/// name, so the app can end between any two steps: without a record there was no upload yet, and with one the copy is
/// complete.
struct UploadStore: Sendable {
    private enum Part: String {
        case record = "json", asset, copy = "part"
    }

    /// What was found on the disk.
    struct Content {
        /// In the order in which they were added.
        var records: [UploadRecord] = []
        /// False when something could not be read now. Nothing of it was deleted, and a later look can find it.
        var isComplete = true
    }

    private static let folder = "uploads"

    let folders: AccountFolders

    // MARK: Reading

    /// Reads the uploads that are not `known`, and deletes what is left of those that never became one.
    func read(except known: Set<UUID>) -> Content {
        var content = Content()
        do {
            for folder in try folders.existing(Self.folder, in: .lasting) {
                let names = try FileManager.default.contentsOfDirectory(atPath: folder.path(percentEncoded: false))
                let others = names.filter { name in !known.contains { Self.id(of: name) == $0 } }
                read(others, in: folder, to: &content)
            }
        } catch {
            content.isComplete = false
        }
        return content
    }

    private func read(_ names: [String], in folder: URL, to content: inout Content) {
        let present = Set(names)
        let ids = Set(names.compactMap(Self.id)).filter { present.contains(Self.name(.record, $0)) }
        for name in names where !ids.contains(where: { Self.id(of: name) == $0 }) {
            try? FileManager.default.removeItem(at: folder.appending(path: name))
        }
        for id in ids {
            let record = Self.file(.record, id, in: folder)
            // parity-ops: none, it reads a file that the app has written
            guard let data = try? Data(contentsOf: record) else {
                content.isComplete = false
                continue
            }
            // A record that this version cannot read stays with its file until the account goes.
            guard let upload = try? JSONDecoder().decode(UploadRecord.self, from: data) else { continue }
            if present.contains(Self.name(.asset, id)) {
                content.records.append(upload)
            } else if present.contains(Self.name(.copy, id)) {
                if (try? finish(id, in: folder)) != nil { content.records.append(upload) }
            } else {
                try? FileManager.default.removeItem(at: record)
            }
        }
    }

    // MARK: Writing

    /// Where the copy of a new file goes.
    func copy(for id: UUID, of owner: DataOwner) throws(Failure) -> URL {
        Self.file(.copy, id, in: try folders.folder(Self.folder, of: owner, in: .lasting))
    }

    /// Takes over the copy, which is complete.
    func add(_ upload: UploadRecord) throws(Failure) {
        do {
            try write(upload)
            try finish(upload.id, in: folder(of: upload.target.owner))
        } catch {
            remove(upload.id, of: upload.target.owner)
            throw .storage
        }
    }

    func asset(of upload: UploadRecord) -> URL { Self.file(.asset, upload.id, in: folder(of: upload.target.owner)) }

    func write(_ upload: UploadRecord) throws(Failure) {
        do {
            let file = Self.file(.record, upload.id, in: folder(of: upload.target.owner))
            try JSONEncoder().encode(upload).write(to: file, options: .atomic)
        } catch {
            throw .storage
        }
    }

    func remove(_ id: UUID, of owner: DataOwner) {
        for part in [Part.copy, .asset, .record] {
            try? FileManager.default.removeItem(at: Self.file(part, id, in: folder(of: owner)))
        }
    }

    private func finish(_ id: UUID, in folder: URL) throws {
        try FileManager.default.moveItem(at: Self.file(.copy, id, in: folder), to: Self.file(.asset, id, in: folder))
    }

    // MARK: Names

    private func folder(of owner: DataOwner) -> URL { folders.location(Self.folder, of: owner, in: .lasting) }

    private static func name(_ part: Part, _ id: UUID) -> String { "\(id.uuidString).\(part.rawValue)" }

    private static func file(_ part: Part, _ id: UUID, in folder: URL) -> URL { folder.appending(path: name(part, id)) }

    /// Nil for a name that is none of an upload, such as what is left of a write that did not end.
    private static func id(of name: String) -> UUID? { UUID(uuidString: String(name.prefix { $0 != "." })) }
}
