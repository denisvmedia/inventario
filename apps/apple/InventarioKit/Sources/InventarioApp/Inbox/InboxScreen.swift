import InventarioCore
import SwiftUI

/// The root of the tab Inbox: drafts, items to review, and files that the server has scanned.
struct InboxScreen: View {
    @Environment(\.open) private var open
    @Environment(Banners.self) private var banners: Banners?
    @State private var board = Once<InboxBoard>()
    private let workspace: Workspace
    private let service: (any InboxService)?

    init(_ workspace: Workspace, service: (any InboxService)? = nil) {
        self.workspace = workspace
        self.service = service
    }

    var body: some View {
        let board = board.value(makeBoard)
        InboxEntries(list: board.list, board: board, workspace: workspace)
            .id(board.reason)
            .refreshable {
                workspace.reload()
                await board.list.finish(workspace.version)
            }
            .modifier(BelowBar())
            .filtersBelowTitle { ReasonsRow(board: board) }
            .pageBackground()
            .rootBar(.Shell.inbox)
    }

    private func makeBoard() -> InboxBoard {
        let board = InboxBoard(in: workspace, kept: open.kept, banners: banners, service: service)
        open.keep(board)
        return board
    }
}

/// The filters in one row, like the parts of Activity. It scrolls to the side when they do not fit.
private struct ReasonsRow: View {
    let board: InboxBoard

    var body: some View {
        ScrollViewReader { reader in
            ScrollView(.horizontal) {
                HStack(spacing: BarSize.spacing) {
                    ForEach(InboxReason.allCases, id: \.self) { reason in chip(reason) }
                }
                .padding(.horizontal, BarSize.margin)
            }
            .scrollIndicators(.hidden)
            .scrollBounceBehavior(.basedOnSize, axes: .horizontal)
            .onChange(of: board.reason, initial: true) { _, reason in
                withAnimation { reader.scrollTo(reason, anchor: .center) }
            }
        }
        .buttonStyle(.plain)
        .modifier(ChipRowHeight())
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("inbox-reasons")
    }

    private func chip(_ reason: InboxReason) -> some View {
        let isOn = reason == board.reason
        return Button {
            board.reason = reason
        } label: {
            Text(reason.label)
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
        .accessibilityIdentifier("reason-\(reason.rawValue)")
        .id(reason)
    }
}

extension InboxReason {
    var label: LocalizedStringResource {
        switch self {
        case .all: .Items.all
        case .draft: .Inbox.inboxDrafts
        case .itemDraft: .Inbox.inboxReview
        case .intake: .Inbox.inboxBatches
        }
    }
}

/// One list with what stands around it: the failure, the empty text and the next page.
private struct InboxEntries: View {
    @Environment(\.open) private var open
    @Environment(\.returns) private var returns
    @Environment(\.frameLayout) private var layout
    /// The draft that goes away when the person agrees.
    @State private var unwanted: InboxEntry.ID?
    let list: InboxList
    let board: InboxBoard
    let workspace: Workspace

    private static var start: String { "start" }
    /// The least width of a card on a wide window.
    private static let card: CGFloat = 380

    var body: some View {
        let entries = board.entries(of: list)
        let symbols = Dictionary(workspace.itemTypes.map { ($0.slug, $0.symbol) }) { first, _ in first }
        let columns = layout.isWide && !layout.isLargeText
            ? max(1, GridSize.count(in: layout.size.width - 2 * BarSize.margin, of: Self.card)) : 1
        ScrollViewReader { reader in
            Group {
                if columns > 1 { grid(entries, columns, symbols) } else { rows(entries, symbols) }
            }
            .onChange(of: returns[.inbox]) { withAnimation { reader.scrollTo(Self.start, anchor: .top) } }
        }
        .scrollContentBackground(.hidden)
        .accessibilityIdentifier("inbox-list")
        // Each list is a view of its own, so it also loads when the person goes through the filters quickly.
        .task(id: workspace.version) { list.load(workspace.version) }
    }

    private func rows(_ entries: [InboxEntry]?, _ symbols: [String: String]) -> some View {
        // Where the words begin.
        let line: CGFloat = layout.isLargeText ? 16 : 86
        let hasContent = entries.map { !$0.isEmpty || list.hasMore } ?? false
        return List {
            Section {
                // One row that is always there, so that there is something to scroll to.
                VStack(spacing: 0) { top(entries, columns: 1) }
                    .padding(.top, 8)
                    .frame(maxWidth: .infinity)
                    // An empty scroll anchor must never become an unnamed row for VoiceOver.
                    .accessibilityHidden(list.failure == nil && hasContent)
                    .id(Self.start)
            }
            .modifier(PlainSection())
            Section {
                ForEach(entries ?? []) { entry in
                    row(entry, symbols)
                        .contextMenu { discardButton(entry) }
                        .swipeActions(edge: .trailing, allowsFullSwipe: false) { discardButton(entry) }
                        .listRowInsets(EdgeInsets())
                        .listRowBackground(Color.brandSurface)
                        .alignmentGuide(.listRowSeparatorLeading) { _ in line }
                }
            }
            Section {
                VStack(spacing: 0) { bottom }
                    .frame(maxWidth: .infinity, minHeight: 1)
                    .accessibilityHidden(list.nextFailure == nil && !list.hasMore)
            }
            .modifier(PlainSection())
        }
        .environment(\.defaultMinListRowHeight, 1)
        .contentMargins(.top, 0, for: .scrollContent)
    }

    private func grid(_ entries: [InboxEntry]?, _ columns: Int, _ symbols: [String: String]) -> some View {
        ScrollView {
            VStack(spacing: 0) {
                VStack(spacing: 0) { top(entries, columns: columns) }
                    .padding(.top, 8)
                    .id(Self.start)
                LazyVGrid(columns: GridSize.columns(columns), spacing: GridSize.gap) {
                    ForEach(entries ?? []) { entry in
                        row(entry, symbols)
                            .frame(maxHeight: .infinity)
                            .background(Color.brandSurface, in: .rect(cornerRadius: 18))
                            .contentShape(.contextMenuPreview, .rect(cornerRadius: 18))
                            .contextMenu { discardButton(entry) }
                            .accessibilityActions { discardButton(entry) }
                    }
                }
                .padding(.horizontal, BarSize.margin)
                bottom
            }
        }
    }

    private func row(_ entry: InboxEntry, _ symbols: [String: String]) -> some View {
        InboxRow(
            look: InboxLook(entry, typeSymbol: symbols[entry.itemType] ?? ItemType.symbol(of: entry.itemType)),
            open: route(to: entry).map { route in { open(route) } }
        )
        .confirmationDialog(
            Text(.Common.delete), isPresented: Binding { unwanted == entry.id } set: { if !$0 { unwanted = nil } }
        ) {
            Button(.Common.delete, role: .destructive) { withAnimation { board.discard(entry) } }
                .accessibilityIdentifier("confirm-discard")
        } message: {
            Text(.Inbox.discardSavedDraftConfirmation)
        }
        .onAppear { if list.isNearEnd(entry) { more() } }
    }

    /// Nil for a draft when the person may only look, because its form is there to change it.
    private func route(to entry: InboxEntry) -> Route? {
        switch entry.kind {
        case .draft: workspace.canWrite ? .draft(id: entry.record) : nil
        case .item: .item(id: entry.record)
        case .scan: .batch(id: entry.record)
        case nil: nil
        }
    }

    @ViewBuilder private func discardButton(_ entry: InboxEntry) -> some View {
        if entry.kind == .draft, workspace.canWrite {
            // Not the role of a deletion: with it, the row goes away before the person has agreed.
            Button(.Common.delete, systemImage: "trash") { unwanted = entry.id }
                .tint(.brandDanger)
                .accessibilityIdentifier("discard-draft")
        }
    }

    // MARK: - Around the entries

    @ViewBuilder private func top(_ entries: [InboxEntry]?, columns: Int) -> some View {
        if let failure = list.failure {
            FailureRow(failure) { workspace.reload() }
        } else if entries == nil {
            Skeleton(columns: columns).padding(.horizontal, BarSize.margin)
        } else if entries?.isEmpty == true, !list.hasMore {
            EmptyState(
                Text(.Inbox.inboxEmpty), symbol: "checkmark.circle", explanation: Text(.Inbox.inboxEmptyHint)
            )
            .padding(.vertical, 24)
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
                        Text(verbatim: "Needs review").font(.subheadline)
                    }
                    Spacer(minLength: 0)
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 8)
                .frame(minHeight: InboxRow.height)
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
