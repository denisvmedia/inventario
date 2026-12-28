import Foundation
import Synchronization

@testable import InventarioApp
@testable import InventarioCore

/// A server without a network that has files, and takes every change to them.
nonisolated final class StubFileServer: FileListService, FileWriting, FileEditing {
    struct Request: Equatable {
        let query: FileQuery
        let page: Int
        let size: Int
    }

    enum Change: Equatable {
        case trashed([Attachment.ID])
        case tags([Attachment.ID], added: [String], removed: [String])
        case attached(Attachment.ID, item: String?)
        case review(Attachment.ID)
        case saved(FileDetails)
    }

    struct Answers {
        var files: [Attachment] = []
        var tags: Result<[ItemTag], Failure> = .success([])
        var details: Result<FileDetails, Failure> = .failure(.missing)
        /// Whether the server takes the kind of a file.
        var takesKind = true
        /// What becomes of a change to several files. Nil for one that works.
        var result: ChangeResult?
        var failure: Failure?
        var requests: [Request] = []
        var changes: [Change] = []
        /// The keys of the reviews that somebody has asked for.
        var keys: [String] = []
        /// Runs before the next change.
        var before: (@Sendable () async -> Void)?
    }

    private let answers: Mutex<Answers>

    init(_ files: [Attachment] = []) { answers = Mutex(Answers(files: files)) }

    var now: Answers { answers.withLock { $0 } }

    func change(_ body: (inout Answers) -> Void) { answers.withLock { body(&$0) } }

    private func note(_ change: Change) async throws {
        let before = answers.withLock { answers in
            answers.changes.append(change)
            defer { answers.before = nil }
            return answers.before
        }
        await before?()
        if let failure = now.failure { throw failure }
    }

    func files(
        in inventory: Inventory, _ query: FileQuery, page: Int, size: Int
    ) async throws -> Page<Attachment> {
        change { $0.requests.append(Request(query: query, page: page, size: size)) }
        let now = now
        if let failure = now.failure { throw failure }
        let entries = now.files.dropFirst((page - 1) * size).prefix(size)
        return Page(entries: Array(entries), hasMore: page * size < now.files.count, total: now.files.count)
    }

    func fileTags(of inventory: Inventory) async throws -> [ItemTag] { try now.tags.get() }

    func details(of file: Attachment.ID, in inventory: Inventory) async throws -> FileDetails {
        try now.details.get()
    }

    func save(_ details: FileDetails, of file: Attachment.ID, in inventory: Inventory) async throws -> Bool {
        try await note(.saved(details))
        return now.takesKind
    }

    func moveToTrash(file: Attachment.ID, in inventory: Inventory) async throws { try await note(.trashed([file])) }

    func moveToTrash(files: [Attachment.ID], in inventory: Inventory) async -> ChangeResult {
        try? await note(.trashed(files))
        return now.result ?? ChangeResult(changed: files)
    }

    func changeTags(
        ofFiles files: [Attachment.ID], added: [String], removed: [String], in inventory: Inventory
    ) async -> ChangeResult {
        try? await note(.tags(files, added: added, removed: removed))
        return now.result ?? ChangeResult(changed: files)
    }

    func attach(_ file: Attachment, to target: UploadTarget) async throws {
        try await note(.attached(file.id, item: target.entity))
    }

    func startReview(of file: Attachment.ID, key: String, in inventory: Inventory) async throws -> String {
        change { $0.keys.append(key) }
        try await note(.review(file))
        return "review of \(file)"
    }
}

extension ItemTag {
    static func sample(_ slug: String, _ label: String) -> ItemTag {
        ItemTag(id: slug, slug: slug, label: label, color: nil, itemCount: 0)
    }
}
