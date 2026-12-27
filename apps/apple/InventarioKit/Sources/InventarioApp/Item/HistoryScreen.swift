import InventarioCore
import SwiftUI

extension Connection: HistoryService {}

/// What the page of a history asks the server for.
protocol HistoryService: Sendable {
    func history(ofItem id: Item.ID, in inventory: Inventory, page: Int) async throws -> Page<ItemEvent>
}

/// The changes of an item as far as they are loaded, the newest one first.
@Observable
final class HistoryModel {
    /// Nil before the first answer. They stay when a new load fails.
    private(set) var events: [ItemEvent]?
    private(set) var failure: Failure?
    private(set) var hasMore = false
    /// Why the next page is missing.
    private(set) var nextFailure: Failure?

    /// How many pages are loaded.
    @ObservationIgnored private var pages = 1
    /// Counts the loads from the start. What an earlier one still does is out of date.
    @ObservationIgnored private var turn = 0
    @ObservationIgnored private var isLoading = false
    /// Whether the end of the list came into sight during a load from the start.
    @ObservationIgnored private var isMoreDue = false
    /// The turn whose next page is on its way.
    @ObservationIgnored private var turnOfMore: Int?
    /// The version of the workspace that the last load was for, once it has ended.
    @ObservationIgnored private var settled = -1
    @ObservationIgnored private let item: Item.ID
    @ObservationIgnored private let inventory: Inventory
    @ObservationIgnored private let service: any HistoryService
    /// Gets each failure, because the page loads again when the server is back in reach.
    @ObservationIgnored private let missed: (Failure) -> Void

    init(
        _ item: Item.ID, in inventory: Inventory, service: any HistoryService, missed: @escaping (Failure) -> Void
    ) {
        self.item = item
        self.inventory = inventory
        self.service = service
        self.missed = missed
    }

    /// Loads as much as there was, for a version of the workspace that is not here yet.
    func load(_ version: Int) async {
        guard version != settled || failure != nil else { return }
        settled = -1
        turn += 1
        let own = turn
        isLoading = true
        isMoreDue = false
        failure = nil
        nextFailure = nil
        do {
            var fresh: [ItemEvent] = []
            var number = 0
            var page: Page<ItemEvent>
            repeat {
                number += 1
                page = try await service.history(ofItem: item, in: inventory, page: number)
                guard own == turn else { return }
                fresh = Self.join(fresh, page)
            } while page.hasMore && number < pages
            (events, hasMore, pages) = (fresh, page.hasMore, number)
        } catch {
            guard own == turn else { return }
            failure = note(error)
        }
        isLoading = false
        guard !Task.isCancelled else { return }
        settled = version
        if isMoreDue, failure == nil { await loadMore() }
    }

    /// Loads the next page, if there is one.
    func loadMore() async {
        guard !isLoading else {
            isMoreDue = true
            return
        }
        let own = turn
        guard hasMore, turnOfMore != own else { return }
        turnOfMore = own
        defer { if turnOfMore == own { turnOfMore = nil } }
        nextFailure = nil
        do {
            let page = try await service.history(ofItem: item, in: inventory, page: pages + 1)
            guard own == turn else { return }
            (events, hasMore, pages) = (Self.join(events ?? [], page), page.hasMore, pages + 1)
        } catch {
            if own == turn { nextFailure = note(error) }
        }
    }

    /// Waits until the changes are those of this version.
    func finish(_ version: Int) async {
        while settled < version {
            guard (try? await Task.sleep(for: .milliseconds(50))) != nil else { return }
        }
    }

    /// A new change moves the others to the next page, and then one comes twice.
    private static func join(_ known: [ItemEvent], _ page: Page<ItemEvent>) -> [ItemEvent] {
        known + page.entries.filter { event in !known.contains { $0.id == event.id } }
    }

    /// Nil for a request that was canceled.
    private func note(_ error: any Error) -> Failure? {
        guard !Task.isCancelled, let failure = error as? Failure else { return nil }
        missed(failure)
        return failure
    }
}

/// Who changed an item, and when.
struct HistoryScreen: View {
    @State private var model = Once<HistoryModel>()
    private let workspace: Workspace
    private let item: String

    init(_ workspace: Workspace, item: String) {
        self.workspace = workspace
        self.item = item
    }

    var body: some View {
        let model = model.value {
            HistoryModel(
                item, in: workspace.inventory, service: workspace.connection, missed: workspace.missed
            )
        }
        List {
            // At the top, because a refresh begins there.
            if let failure = model.failure {
                FailureRow(failure) { workspace.reload() }
                    .listRowBackground(Color.clear)
                    .listRowSeparator(.hidden)
            }
            ForEach(model.events ?? []) { event in
                EventRow(event: event, workspace: workspace)
                    .onAppear {
                        if event.id == model.events?.last?.id { Task { await model.loadMore() } }
                    }
            }
            .listRowBackground(Color.brandSurface)
            bottom(model).listRowBackground(Color.clear).listRowSeparator(.hidden)
        }
        .contentMargins(.top, 8, for: .scrollContent)
        .scrollContentBackground(.hidden)
        .background(Color.brandBackground, ignoresSafeAreaEdges: .all)
        .overlay {
            if model.events?.isEmpty == true, model.failure == nil {
                EmptyState(Text(.Item.historyEmpty), symbol: "clock.arrow.circlepath")
            }
        }
        .navigationTitle(Text(.Item.history))
        .navigationBarTitleDisplayMode(.inline)
        .refreshable {
            workspace.reload()
            await model.finish(workspace.version)
        }
        .task(id: workspace.version) {
            await model.load(workspace.version)
        }
    }

    @ViewBuilder private func bottom(_ model: HistoryModel) -> some View {
        if let failure = model.nextFailure {
            FailureRow(failure) { Task { await model.loadMore() } }
        } else if model.events == nil && model.failure == nil || model.hasMore {
            ProgressLine()
        }
    }
}

private struct EventRow: View {
    /// As wide as the widest symbol in the text size of the person.
    @ScaledMetric(relativeTo: .body) private var symbolWidth = 28
    let event: ItemEvent
    let workspace: Workspace

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 14) {
            Image(systemName: event.symbol)
                .foregroundStyle(.tint)
                .frame(width: symbolWidth)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(event.label)
                let detail = event.detail(in: workspace)
                if !detail.isBlank { Text(verbatim: detail).font(.subheadline) }
                Text(verbatim: event.line).font(.footnote).foregroundStyle(.brandMuted)
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("event")
    }
}
