import InventarioCore
import Observation

/// The photos and documents of a place, as far as they are loaded.
@Observable
final class PlaceFiles {
    let kind: PlaceKind
    let id: String
    /// Nil before the first answer.
    private(set) var rows: [Attachment]?
    private(set) var hasMore = false
    private(set) var isLoading = false
    private(set) var failure: Failure?
    /// Why the next page is missing. The rows before it stay.
    private(set) var nextFailure: Failure?
    /// The file that is taken away from the place when the person agrees.
    var unwanted: Attachment?
    let removal = Submission()

    /// The version of the workspace that the last load was for, once it has ended.
    @ObservationIgnored private var settled = -1
    @ObservationIgnored private var pages = 0
    /// Whether somebody has come near the end and the next page is not there yet. The rows in sight do not ask for it a
    /// second time, so the next load brings it along.
    @ObservationIgnored private var needsMore = false
    /// When one of these rows comes into sight, the next page is due.
    @ObservationIgnored private var tail: Set<Attachment.ID> = []
    /// Counts the loads. Whatever an earlier one still does is out of date.
    @ObservationIgnored private var turn = 0
    @ObservationIgnored private let workspace: Workspace
    @ObservationIgnored private let service: any PlaceService

    /// How many rows before the end the next page is asked for.
    private static let margin = 10

    init(_ kind: PlaceKind, _ id: String, in workspace: Workspace, service: (any PlaceService)? = nil) {
        self.kind = kind
        self.id = id
        self.workspace = workspace
        self.service = service ?? workspace.connection
    }

    /// Loads the files for a version of the workspace, unless they are here already: as many pages as there were. The
    /// old ones stay until the new ones are there.
    func load(_ version: Int) async {
        guard version != settled || failure != nil else { return }
        settled = -1
        turn += 1
        let own = turn
        let wanted = pages + (needsMore ? 1 : 0)
        isLoading = true
        (failure, nextFailure) = (nil, nil)
        defer { if own == turn { isLoading = false } }
        do {
            var found: [Attachment] = []
            var number = 0
            var page: Page<Attachment>
            repeat {
                number += 1
                page = try await service.files(of: kind, id, in: workspace.inventory, page: number)
                guard own == turn, !Task.isCancelled else { return }
                found += page.entries
            } while page.hasMore && number < wanted
            show(found, page, pages: number)
        } catch {
            guard own == turn, !Task.isCancelled else { return }
            failure = note(error)
        }
        settled = version
    }

    func loadMore() async {
        guard hasMore, !isLoading else { return }
        let own = turn
        (isLoading, needsMore) = (true, true)
        nextFailure = nil
        do {
            let page = try await service.files(of: kind, id, in: workspace.inventory, page: pages + 1)
            guard own == turn else { return }
            show((rows ?? []) + page.entries, page, pages: pages + 1)
        } catch {
            guard own == turn else { return }
            nextFailure = note(error)
        }
        isLoading = false
    }

    /// Whether the next page is due now that `row` is in sight.
    func isNearEnd(_ row: Attachment.ID) -> Bool { tail.contains(row) }

    /// Waits until the files are those of this version, so that the sign of a pull goes away with the old ones.
    func finish(_ version: Int) async {
        while settled < version {
            guard (try? await Task.sleep(for: .milliseconds(50))) != nil else { return }
        }
    }

    /// A file can move to another page between two requests, and then it comes twice.
    private func show(_ found: [Attachment], _ page: Page<Attachment>, pages: Int) {
        var known: Set<Attachment.ID> = []
        let rows = found.filter { known.insert($0.id).inserted }
        self.rows = rows
        (self.pages, needsMore) = (pages, false)
        hasMore = page.hasMore
        tail = hasMore ? Set(rows.suffix(Self.margin).map(\.id)) : []
    }

    private func note(_ error: any Error) -> Failure {
        let failure = error as? Failure ?? .unexpected
        workspace.missed(failure)
        return failure
    }

    /// Takes a file away from the place. The page can be gone when the server answers, so a banner tells a failure.
    func remove(_ file: Attachment, banners: Banners?) {
        removal.run { [service, workspace, kind, id] in
            try await service.unlink(file, from: kind, id, in: workspace.inventory)
        } onSuccess: { [workspace] in
            workspace.reload()
        } onFailure: {
            banners?.show($0.text)
        }
    }

    /// What else the file belongs to. That it belongs to this place is no news here.
    func others(of file: Attachment) -> [Attachment.Link] {
        file.owners.filter { $0.entityType != kind.rawValue || $0.entityId != id }
    }
}
