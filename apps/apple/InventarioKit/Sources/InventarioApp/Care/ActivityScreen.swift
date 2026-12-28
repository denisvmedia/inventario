import InventarioCore
import SwiftUI

/// The root of the tab Activity: what comes next, what is away, and which warranty ends when.
struct ActivityScreen: View {
    @Environment(\.open) private var open
    @Environment(Banners.self) private var banners: Banners?
    @State private var board = Once<ActivityBoard>()
    @State private var acts = Once<CareActs>()
    @State private var isPicking = false
    /// The item for a new record. Its form opens when the sheet with the items is gone.
    @State private var picked: Item.ID?
    private let workspace: Workspace
    private let service: (any ActivityService)?

    init(_ workspace: Workspace, service: (any ActivityService)? = nil) {
        self.workspace = workspace
        self.service = service
    }

    var body: some View {
        let board = board.value(makeBoard)
        let acts = acts.value { CareActs(in: workspace, banners: banners) }
        let list = board.list
        ActivityEntries(list: list, board: board, acts: acts, workspace: workspace)
            .id("\(list.part.rawValue) \(list.filter)")
            .refreshable {
                workspace.reload()
                await board.list.finish(workspace.version)
            }
            .modifier(BelowBar())
            .safeAreaBar(edge: .top, spacing: 0) { PartsRow(board: board) }
            .pageBackground()
            .rootBar(.Shell.activity)
            .toolbar {
                if workspace.canWrite, let kind = board.part.newKind {
                    ToolbarItem(placement: .topBarTrailing) {
                        Button(kind.addLabel, systemImage: "plus") { isPicking = true }
                            .accessibilityIdentifier("add-activity")
                    }
                }
            }
            .sheet(isPresented: $isPicking) {
                if let picked, let kind = board.part.newKind { acts.open(.add(kind, pieces: nil), of: picked) }
                picked = nil
            } content: {
                ItemPicker(workspace: workspace) { picked = $0?.id }
            }
            .modifier(CareLayer(acts: acts, workspace: workspace))
    }

    private func makeBoard() -> ActivityBoard {
        let board = ActivityBoard(in: workspace, kept: open.kept, service: service)
        open.keep(board)
        return board
    }
}

/// The parts of the tab in one row. It scrolls to the side when they do not fit.
private struct PartsRow: View {
    let board: ActivityBoard

    var body: some View {
        ScrollViewReader { reader in
            ScrollView(.horizontal) {
                HStack(spacing: BarSize.spacing) {
                    ForEach(board.parts, id: \.self) { part in chip(part) }
                }
                .padding(.horizontal, BarSize.margin)
            }
            .scrollIndicators(.hidden)
            .scrollBounceBehavior(.basedOnSize, axes: .horizontal)
            .onChange(of: board.part, initial: true) { _, part in
                withAnimation { reader.scrollTo(part, anchor: .center) }
            }
        }
        .buttonStyle(.plain)
        .modifier(ChipRowHeight())
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("activity-parts")
    }

    private func chip(_ part: Activity) -> some View {
        let isOn = part == board.part
        return Button {
            board.part = part
        } label: {
            Text(part.label)
                .font(.subheadline.weight(.medium))
                .lineLimit(1)
                .foregroundStyle(isOn ? .brandOnAccent : .primary)
                .padding(.horizontal, 13)
                .fixedSize()
                .padding(.vertical, 4)
                .frame(minHeight: 34)
                .background(isOn ? Color.accentColor : Color.brandSurface, in: .capsule)
                .frame(minHeight: BarSize.button)
                .contentShape(.rect)
        }
        .accessibilityAddTraits(isOn ? .isSelected : [])
        .accessibilityIdentifier("part-\(part.rawValue)")
        .id(part)
    }
}

/// One list with what stands around it: the filter, the failure, the empty text and the next page.
private struct ActivityEntries: View {
    @Environment(\.open) private var open
    @Environment(\.returns) private var returns
    @Environment(\.frameLayout) private var layout
    let list: ActivityList
    let board: ActivityBoard
    let acts: CareActs
    let workspace: Workspace

    private static var start: String { "start" }
    /// The least width of a card on a wide window.
    private static let card: CGFloat = 380

    var body: some View {
        let looks = Looks(workspace)
        let columns = layout.isWide && !layout.isLargeText
            ? max(1, GridSize.count(in: layout.size.width - 2 * BarSize.margin, of: Self.card)) : 1
        ScrollViewReader { reader in
            Group {
                if columns > 1 { grid(columns, looks) } else { rows(looks) }
            }
            .onChange(of: returns[.activity]) { withAnimation { reader.scrollTo(Self.start, anchor: .top) } }
        }
        .scrollContentBackground(.hidden)
        .accessibilityIdentifier("activity-list")
        // Each list is a view of its own, so it also loads when the person goes through the parts quickly.
        .task(id: workspace.version) { list.load(workspace.version) }
    }

    private func rows(_ looks: Looks) -> some View {
        // Where the words begin.
        let line: CGFloat = layout.isLargeText ? 16 : 86
        return List {
            Section {
                // One row that is always there, so that there is something to scroll to.
                VStack(spacing: 0) { top(columns: 1) }.frame(maxWidth: .infinity, minHeight: 1).id(Self.start)
            }
            .modifier(PlainSection())
            Section {
                ForEach(list.entries ?? []) { entry in
                    row(entry, looks)
                        .contextMenu { actions(entry) }
                        .swipeActions(edge: .leading, allowsFullSwipe: true) { finishSwipe(entry) }
                        .swipeActions(edge: .trailing, allowsFullSwipe: false) { deleteSwipe(entry) }
                        .listRowInsets(EdgeInsets())
                        .listRowBackground(Color.brandSurface)
                        .alignmentGuide(.listRowSeparatorLeading) { _ in line }
                }
            }
            Section {
                VStack(spacing: 0) { bottom }.frame(maxWidth: .infinity, minHeight: 1)
            }
            .modifier(PlainSection())
        }
        .environment(\.defaultMinListRowHeight, 1)
        .contentMargins(.top, 0, for: .scrollContent)
    }

    private func grid(_ columns: Int, _ looks: Looks) -> some View {
        ScrollView {
            VStack(spacing: 0) {
                VStack(spacing: 0) { top(columns: columns) }.id(Self.start)
                LazyVGrid(columns: GridSize.columns(columns), spacing: GridSize.gap) {
                    ForEach(list.entries ?? []) { entry in
                        row(entry, looks)
                            .frame(maxHeight: .infinity)
                            .background(Color.brandSurface, in: .rect(cornerRadius: 18))
                            .contentShape(.contextMenuPreview, .rect(cornerRadius: 18))
                            .contextMenu { actions(entry) }
                            .accessibilityActions { actions(entry) }
                    }
                }
                .padding(.horizontal, BarSize.margin)
                bottom
            }
        }
    }

    private func row(_ entry: ActivityEntry, _ looks: Looks) -> some View {
        ActivityRow(
            entry: entry, look: ActivityLook(entry, today: looks.today),
            itemSymbol: looks.symbol(of: entry.item.type), open: { open(.item(id: entry.item.id)) },
            finish: openRecord(entry).map { record in { acts.open(.finish(record), of: entry.item.id) } }
        )
        .onAppear { if list.isNearEnd(entry) { more() } }
    }

    /// The record that this person can end or delete.
    private func openRecord(_ entry: ActivityEntry) -> CareRecord? {
        workspace.canWrite ? entry.record.flatMap { $0.isOpen ? $0 : nil } : nil
    }

    @ViewBuilder private func actions(_ entry: ActivityEntry) -> some View {
        finishSwipe(entry)
        deleteSwipe(entry)
    }

    @ViewBuilder private func finishSwipe(_ entry: ActivityEntry) -> some View {
        if let record = openRecord(entry), let labels = record.kind.finishLabels {
            Button(labels.button, systemImage: "checkmark") { acts.open(.finish(record), of: entry.item.id) }
                .tint(.accentColor)
        }
    }

    @ViewBuilder private func deleteSwipe(_ entry: ActivityEntry) -> some View {
        if let record = openRecord(entry) {
            // Not the role of a deletion: with it, the row goes away before the person has agreed.
            Button(record.kind.deleteLabel, systemImage: "trash") {
                acts.unwanted = CareActs.Unwanted(record: record, item: entry.item.id)
            }
            .tint(.brandDanger)
        }
    }

    // MARK: - Around the entries

    @ViewBuilder private func top(columns: Int) -> some View {
        if list.part.filters.count > 1 { FilterMenu(board: board) } else { Color.clear.frame(height: 8) }
        if let failure = list.failure {
            FailureRow(failure) { workspace.reload() }
        } else if list.entries == nil {
            Skeleton(columns: columns).padding(.horizontal, BarSize.margin)
        } else if list.entries?.isEmpty == true {
            EmptyState(Text(.Care.trackingEmpty), symbol: list.part.symbol).padding(.vertical, 24)
        }
    }

    @ViewBuilder private var bottom: some View {
        if let failure = list.nextFailure {
            FailureRow(failure, retry: more)
        } else if list.hasMore {
            // The rows of the last page can leave room for this line. No row comes into sight then.
            ProgressLine()
                .onScrollVisibilityChange(threshold: 0.1) { if $0 { more() } }
                .id(list.entries?.count)
        }
    }

    private func more() { Task { await list.loadMore() } }

    /// What all rows need, so that none has to search for it.
    private struct Looks {
        let symbols: [String: String]
        let today = Day.today()

        init(_ workspace: Workspace) {
            symbols = Dictionary(workspace.itemTypes.map { ($0.slug, $0.symbol) }) { first, _ in first }
        }

        func symbol(of type: String) -> String { symbols[type] ?? ItemType.symbol(of: type) }
    }
}

/// Shows the filter of the list, and offers the others.
private struct FilterMenu: View {
    @Bindable var board: ActivityBoard

    var body: some View {
        HStack(spacing: 0) {
            menu
            Spacer(minLength: 0)
        }
        .padding(.horizontal, BarSize.margin)
        // Without this, VoiceOver finds a button as wide as the row, and a tap on its empty middle opens nothing.
        .accessibilityElement(children: .contain)
    }

    private var menu: some View {
        let part = board.part
        return Menu {
            Picker(selection: $board.filter) {
                ForEach(part.filters, id: \.self) { Text(part.label(of: $0)) }
            } label: {
                Text(part.label)
            }
            .pickerStyle(.inline)
            .labelsHidden()
        } label: {
            HStack(spacing: 5) {
                Text(part.label(of: board.filter))
                    .font(.subheadline.weight(.semibold))
                    .multilineTextAlignment(.leading)
                Image(systemName: "chevron.up.chevron.down").font(.caption.weight(.semibold)).accessibilityHidden(true)
            }
            .foregroundStyle(.tint)
            .frame(minHeight: BarSize.button)
            .contentShape(.rect)
        }
        .accessibilityIdentifier("activity-filter")
    }
}

/// A section without the looks of one, as wide as the list.
private struct PlainSection: ViewModifier {
    func body(content: Content) -> some View {
        content
            .listSectionMargins(.horizontal, 0)
            .listRowInsets(EdgeInsets())
            .listRowBackground(Color.clear)
            .listRowSeparator(.hidden)
            .listSectionSpacing(0)
    }
}

/// Stands in for the entries until the first ones are there.
private struct Skeleton: View {
    let columns: Int

    var body: some View {
        LazyVGrid(columns: GridSize.columns(columns), spacing: columns == 1 ? 0 : GridSize.gap) {
            ForEach(0..<8, id: \.self) { _ in
                HStack(spacing: 14) {
                    RoundedRectangle(cornerRadius: 13).fill(.fill).frame(width: 56, height: 56)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(verbatim: "Something with a name")
                        Text(verbatim: "Lent to somebody").font(.subheadline)
                    }
                    Spacer(minLength: 0)
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 8)
                .frame(minHeight: ActivityRow.height)
                .background(columns == 1 ? .clear : Color.brandSurface, in: .rect(cornerRadius: 18))
            }
        }
        .background(columns == 1 ? Color.brandSurface : .clear, in: .rect(cornerRadius: 26))
        .redacted(reason: .placeholder)
        .accessibilityElement(children: .ignore)
        .accessibilityRepresentation { ProgressView() }
        .accessibilityIdentifier("loading")
    }
}
