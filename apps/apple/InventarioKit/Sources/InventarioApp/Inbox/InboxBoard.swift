import InventarioCore
import Observation

/// What the Inbox asks the server for.
protocol InboxService: Sendable {
    func inbox(of inventory: Inventory, _ reason: InboxReason, page: Int) async throws -> Page<InboxEntry>
    func discard(draft id: ItemDraft.ID, in inventory: Inventory) async throws
}

extension Connection: InboxService {}

/// The lists of the Inbox, one for each filter, and the one that the person looks at.
@Observable
final class InboxBoard: KeptPage {
    var reason: InboxReason
    /// The drafts that the person has discarded. They are out of sight before the server has done it.
    private var discarded: Set<InboxEntry.ID> = []
    @ObservationIgnored private var lists: [InboxReason: InboxList] = [:]
    @ObservationIgnored private let workspace: Workspace
    @ObservationIgnored private let banners: Banners?
    @ObservationIgnored private let service: any InboxService

    /// `kept` is what another board has kept.
    init(in workspace: Workspace, kept: String? = nil, banners: Banners?, service: (any InboxService)? = nil) {
        self.workspace = workspace
        self.banners = banners
        self.service = service ?? workspace.connection
        reason = kept.flatMap(InboxReason.init) ?? .all
    }

    var kept: String? { reason.rawValue }

    /// The list of the filter. The lists that the person has seen keep their entries.
    var list: InboxList {
        if let list = lists[reason] { return list }
        let list = InboxList(reason, in: workspace, service: service)
        lists[reason] = list
        return list
    }

    /// The entries that the person sees. Nil before the first answer.
    func entries(of list: InboxList) -> [InboxEntry]? {
        discarded.isEmpty ? list.entries : list.entries?.filter { !discarded.contains($0.id) }
    }

    /// Discards a draft. It comes back when the server refuses that. Its row is gone by then, so a banner says why.
    func discard(_ entry: InboxEntry) {
        guard discarded.insert(entry.id).inserted else { return }
        Task {
            do {
                try await service.discard(draft: entry.record, in: workspace.inventory)
                workspace.reload()
            } catch {
                discarded.remove(entry.id)
                guard let failure = error as? Failure else { return }
                banners?.show(failure.text)
                // Somebody has made an item of it.
                if failure == .conflict { workspace.reload() }
            }
        }
    }
}

/// The entries of one filter as far as they are loaded.
@Observable
final class InboxList {
    let reason: InboxReason
    /// Nil before the first answer. They stay when a new load fails.
    private(set) var entries: [InboxEntry]?
    private(set) var failure: Failure?
    private(set) var hasMore = false
    /// Why the next page is missing.
    private(set) var nextFailure: Failure?

    /// How many pages are loaded.
    @ObservationIgnored private var pages = 1
    /// The load from the start. It goes on when the person looks at another page meanwhile.
    @ObservationIgnored private var loading: Task<Void, Never>?
    /// The version of the workspace that the last load from the start is for.
    @ObservationIgnored private var version = -1
    /// Whether the end of the list came into sight during a load from the start.
    @ObservationIgnored private var isMoreDue = false
    /// The version whose next page is on its way.
    @ObservationIgnored private var versionOfMore: Int?
    @ObservationIgnored private let workspace: Workspace
    @ObservationIgnored private let service: any InboxService

    init(_ reason: InboxReason, in workspace: Workspace, service: any InboxService) {
        self.reason = reason
        self.workspace = workspace
        self.service = service
    }

    /// Loads as much as there was, for a version of the workspace that is not here yet.
    func load(_ version: Int) {
        guard version != self.version || failure != nil else { return }
        self.version = version
        loading?.cancel()
        isMoreDue = false
        failure = nil
        nextFailure = nil
        loading = Task { await loadFromStart() }
    }

    /// Waits until the entries are those of this version.
    func finish(_ version: Int) async {
        load(version)
        while let loading { await loading.value }
    }

    /// Whether the person will soon need the next page.
    func isNearEnd(_ entry: InboxEntry) -> Bool {
        hasMore && entries?.suffix(8).contains { $0.id == entry.id } == true
    }

    private func loadFromStart() async {
        do {
            var fresh: [InboxEntry] = []
            var number = 0
            var page: Page<InboxEntry>
            repeat {
                number += 1
                page = try await service.inbox(of: workspace.inventory, reason, page: number)
                guard !Task.isCancelled else { return }
                fresh = Self.join(fresh, page)
            } while page.hasMore && number < pages
            (entries, hasMore, pages) = (fresh, page.hasMore, number)
            tellTotal(of: page)
        } catch {
            guard !Task.isCancelled else { return }
            failure = note(error)
        }
        loading = nil
        if isMoreDue, failure == nil { await loadMore() }
    }

    /// Loads the next page, if there is one.
    func loadMore() async {
        guard loading == nil else {
            isMoreDue = true
            return
        }
        let own = version
        guard hasMore, versionOfMore != own else { return }
        versionOfMore = own
        defer { if versionOfMore == own { versionOfMore = nil } }
        nextFailure = nil
        do {
            let page = try await service.inbox(of: workspace.inventory, reason, page: pages + 1)
            guard own == version else { return }
            (entries, hasMore, pages) = (Self.join(entries ?? [], page), page.hasMore, pages + 1)
            tellTotal(of: page)
        } catch {
            if own == version { nextFailure = note(error) }
        }
    }

    /// The badge of the tab has the same number as the list without a filter.
    private func tellTotal(of page: Page<InboxEntry>) {
        if reason == .all, let total = page.total { workspace.inboxHas(total) }
    }

    /// A new entry moves the others to the next page, and then one comes twice.
    private static func join(_ known: [InboxEntry], _ page: Page<InboxEntry>) -> [InboxEntry] {
        known + page.entries.filter { entry in !known.contains { $0.id == entry.id } }
    }

    private func note(_ error: any Error) -> Failure {
        let failure = error as? Failure ?? .unexpected
        workspace.missed(failure)
        return failure
    }
}
