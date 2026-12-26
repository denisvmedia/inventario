import InventarioCore
import SwiftUI

/// What the Activity tab asks the server for.
protocol ActivityService: Sendable {
    func entries(
        of part: Activity, _ filter: String, in inventory: Inventory, page: Int
    ) async throws -> Page<ActivityEntry>
}

extension Connection: ActivityService {}

/// The lists of the Activity tab, and the one that the person looks at.
@Observable
final class ActivityBoard: KeptPage {
    /// The part that the person has chosen. The inventory can hide it later.
    private var wanted: Activity
    private var filters: [Activity: String] = [:]
    @ObservationIgnored private var lists: [String: ActivityList] = [:]
    @ObservationIgnored private let workspace: Workspace
    @ObservationIgnored private let service: any ActivityService

    /// `kept` is what another board has kept.
    init(in workspace: Workspace, kept: String? = nil, service: (any ActivityService)? = nil) {
        self.workspace = workspace
        self.service = service ?? workspace.connection
        let kept = (kept ?? "").split(separator: " ", omittingEmptySubsequences: false).map(String.init)
        wanted = kept.first.flatMap(Activity.init) ?? .upcoming
        if kept.count == 2, wanted.filters.contains(kept[1]) { filters[wanted] = kept[1] }
    }

    var kept: String? { "\(wanted.rawValue) \(filters[wanted] ?? wanted.filters[0])" }

    /// The parts that the inventory shows.
    var parts: [Activity] { Activity.shown(hiding: workspace.inventory.hiddenSections) }

    /// A part that the inventory has begun to hide gives way to the first one.
    var part: Activity {
        get { parts.contains(wanted) ? wanted : parts[0] }
        set { wanted = newValue }
    }

    var filter: String {
        get { filters[part] ?? part.filters[0] }
        set { filters[part] = newValue }
    }

    /// The list for the part and its filter. The lists that the person has seen keep their entries.
    var list: ActivityList {
        let key = "\(part.rawValue) \(filter)"
        if let list = lists[key] { return list }
        let list = ActivityList(
            part, filter: filter, in: workspace.inventory, service: service, missed: workspace.missed
        )
        lists[key] = list
        return list
    }
}

/// The entries of one list as far as they are loaded.
@Observable
final class ActivityList {
    let part: Activity
    let filter: String
    /// Nil before the first answer. They stay when a new load fails.
    private(set) var entries: [ActivityEntry]?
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
    @ObservationIgnored private let inventory: Inventory
    @ObservationIgnored private let service: any ActivityService
    /// Gets each failure, because the page loads again when the server is back in reach.
    @ObservationIgnored private let missed: (Failure) -> Void

    init(
        _ part: Activity, filter: String, in inventory: Inventory, service: any ActivityService,
        missed: @escaping (Failure) -> Void
    ) {
        self.part = part
        self.filter = filter
        self.inventory = inventory
        self.service = service
        self.missed = missed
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
    func isNearEnd(_ entry: ActivityEntry) -> Bool {
        hasMore && entries?.suffix(8).contains { $0.id == entry.id } == true
    }

    private func loadFromStart() async {
        do {
            var fresh: [ActivityEntry] = []
            var number = 0
            var page: Page<ActivityEntry>
            repeat {
                number += 1
                page = try await service.entries(of: part, filter, in: inventory, page: number)
                guard !Task.isCancelled else { return }
                fresh = Self.join(fresh, page)
            } while page.hasMore && number < pages
            entries = arranged(fresh, isComplete: !page.hasMore && number == 1)
            (hasMore, pages) = (page.hasMore, number)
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
            let page = try await service.entries(of: part, filter, in: inventory, page: pages + 1)
            guard own == version else { return }
            (entries, hasMore, pages) = (Self.join(entries ?? [], page), page.hasMore, pages + 1)
        } catch {
            if own == version { nextFailure = note(error) }
        }
    }

    /// The server sorts what is away by the day on which it has left. When all of it is here, what is due first comes
    /// first, and so the late ones are at the top. A list with more pages keeps the order of the server.
    private func arranged(_ entries: [ActivityEntry], isComplete: Bool) -> [ActivityEntry] {
        guard isComplete, part == .loans || part == .services, filter == part.filters[0] else { return entries }
        return entries.sorted {
            guard let one = $0.day else { return false }
            guard let other = $1.day else { return true }
            return one < other
        }
    }

    /// A new entry moves the others to the next page, and then one comes twice.
    private static func join(_ known: [ActivityEntry], _ page: Page<ActivityEntry>) -> [ActivityEntry] {
        known + page.entries.filter { entry in !known.contains { $0.id == entry.id } }
    }

    private func note(_ error: any Error) -> Failure {
        let failure = error as? Failure ?? .unexpected
        missed(failure)
        return failure
    }
}

/// The names of the lists and of their filters.
extension Activity {
    var label: LocalizedStringResource {
        switch self {
        case .upcoming: .Care.upcoming
        case .loans: .Items.lentOut
        case .services: .Items.inService
        case .maintenance: .Care.webMaintenance
        case .warranties: .Items.reportWarranty
        }
    }

    var symbol: String { newKind?.symbol ?? "checkmark.shield" }

    /// The name of one of `filters`.
    func label(of filter: String) -> LocalizedStringResource {
        if self == .upcoming { return .Care.trackingDays(Int(filter) ?? 30) }
        if self == .warranties { return WarrantyState(rawValue: filter)?.label ?? .Items.all }
        return switch filter {
        case "open": .Care.trackingOpen
        case "overdue": .Care.trackingOverdue
        case "returned": .Care.trackingReturned
        case "completed": .Care.trackingCompleted
        default: .Items.all
        }
    }
}
