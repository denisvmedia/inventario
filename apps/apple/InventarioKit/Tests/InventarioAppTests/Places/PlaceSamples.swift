import Foundation
import Synchronization

@testable import InventarioApp
@testable import InventarioCore

extension Location {
    static func sample(
        _ id: String, _ name: String = "", icon: String = "🏠", description: String = "", address: String = ""
    ) -> Location {
        Location(id: id, name: name.isEmpty ? id : name, icon: icon, description: description, address: address)
    }
}

extension Area {
    static func sample(_ id: String, in location: Location.ID, _ name: String = "", icon: String = "🍳") -> Area {
        Area(id: id, location: location, name: name.isEmpty ? id : name, icon: icon)
    }
}

extension StubInventories {
    /// A server with these places.
    convenience init(_ locations: [Location], _ areas: [Area]) {
        self.init()
        change { ($0.locations, $0.areas) = (.success(locations), .success(areas)) }
    }
}

extension Workspace {
    /// An inventory whose places are loaded.
    static func with(
        _ locations: [Location], _ areas: [Area] = [], role: Role = .owner
    ) async throws -> Workspace {
        let workspace = try await Workspace.sample(StubInventories(locations, areas), role: role)
        await workspace.loadLists()
        return workspace
    }
}

/// A server that takes every change and has one list of files.
nonisolated final class StubPlaces: PlaceService {
    enum Change: Equatable {
        case location(LocationEntry, id: String?)
        case area(AreaEntry, id: String?)
        case deleted(PlaceKind, String)
        case unlinked(Attachment.ID, PlaceKind, String)
    }

    struct Answers {
        var totals: Result<[String: PlaceTotal], Failure> = .success([:])
        var files: [Attachment] = []
        /// How many files are on a page.
        var size = 2
        var failure: Failure?
        var changes: [Change] = []
        var totalRequests = 0
        /// The numbers of the pages of files that somebody has asked for.
        var pages: [Int] = []
        /// Runs before the next answer with files.
        var before: (@Sendable () async -> Void)?
    }

    private let answers: Mutex<Answers>

    init(_ files: [Attachment] = []) {
        answers = Mutex(Answers(files: files))
    }

    var now: Answers { answers.withLock { $0 } }

    func change(_ body: (inout Answers) -> Void) { answers.withLock { body(&$0) } }

    private func note(_ change: Change) throws {
        try answers.withLock {
            if let failure = $0.failure { throw failure }
            $0.changes.append(change)
        }
    }

    func placeTotals(in inventory: Inventory) async throws -> [String: PlaceTotal] {
        try answers.withLock {
            $0.totalRequests += 1
            return try $0.totals.get()
        }
    }

    func files(of kind: PlaceKind, _ id: String, in inventory: Inventory, page: Int) async throws -> Page<Attachment> {
        let before = answers.withLock { answers in
            answers.pages.append(page)
            defer { answers.before = nil }
            return answers.before
        }
        await before?()
        let now = now
        if let failure = now.failure { throw failure }
        let entries = now.files.dropFirst((page - 1) * now.size).prefix(now.size)
        return Page(entries: Array(entries), hasMore: page * now.size < now.files.count, total: now.files.count)
    }

    func unlink(_ file: Attachment, from kind: PlaceKind, _ id: String, in inventory: Inventory) async throws {
        try note(.unlinked(file.id, kind, id))
    }

    func save(_ entry: LocationEntry, as id: Location.ID?, in inventory: Inventory) async throws {
        try note(.location(entry, id: id))
    }

    func save(_ entry: AreaEntry, as id: Area.ID?, in inventory: Inventory) async throws {
        try note(.area(entry, id: id))
    }

    func delete(_ kind: PlaceKind, _ id: String, in inventory: Inventory) async throws {
        try note(.deleted(kind, id))
    }
}
