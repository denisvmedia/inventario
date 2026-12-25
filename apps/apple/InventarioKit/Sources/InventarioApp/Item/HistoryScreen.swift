import InventarioCore
import SwiftUI

extension Connection: HistoryService {}

/// What the page of a history asks the server for.
protocol HistoryService: Sendable {
    func history(ofItem id: Item.ID, in inventory: Inventory, page: Int) async throws -> Page<ItemEvent>
}

/// The changes of an item as far as they are loaded.
@Observable
final class HistoryModel {
    /// Nil before the first answer.
    private(set) var events: [ItemEvent]?
    private(set) var failure: Failure?
    private(set) var hasMore = false
    @ObservationIgnored private var pages = 0
    @ObservationIgnored private var isLoading = false
    @ObservationIgnored private var settled = -1
    @ObservationIgnored private let item: Item.ID
    @ObservationIgnored private let inventory: Inventory
    @ObservationIgnored private let service: any HistoryService

    init(_ item: Item.ID, in inventory: Inventory, service: any HistoryService) {
        self.item = item
        self.inventory = inventory
        self.service = service
    }

    /// Loads the newest changes for a version of the workspace, unless they are here already.
    func load(_ version: Int) async {
        guard version != settled else { return }
        settled = -1
        isLoading = false
        pages = 0
        await loadMore()
        if !Task.isCancelled { settled = version }
    }

    /// Loads the next page. The first one takes the place of everything before.
    func loadMore() async {
        guard !isLoading, pages == 0 || hasMore else { return }
        isLoading = true
        defer { isLoading = false }
        failure = nil
        do {
            let page = try await service.history(ofItem: item, in: inventory, page: pages + 1)
            guard !Task.isCancelled else { return }
            let known = pages == 0 ? [] : events ?? []
            // A new change moves the others to the next page, and then one comes twice.
            events = known + page.entries.filter { event in !known.contains { $0.id == event.id } }
            pages += 1
            hasMore = page.hasMore
        } catch {
            if !Task.isCancelled { failure = error as? Failure }
        }
    }

    /// Waits until the changes are those of this version.
    func finish(_ version: Int) async {
        while settled < version {
            guard (try? await Task.sleep(for: .milliseconds(50))) != nil else { return }
        }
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
            HistoryModel(item, in: workspace.inventory, service: workspace.connection)
        }
        List {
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
            if let failure = model.failure { workspace.missed(failure) }
        }
    }

    @ViewBuilder private func bottom(_ model: HistoryModel) -> some View {
        if let failure = model.failure {
            FailureRow(failure) { Task { await model.loadMore() } }
        } else if model.events == nil || model.hasMore {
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
