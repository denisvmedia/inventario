import InventarioCore
import SwiftUI

/// What a person can do to an item from its page.
@Observable
final class ItemActs {
    var canMove: Bool { workspace.canWrite && workspace.canMoveItems }
    var asksForTrash = false
    /// The link that goes away when the person agrees.
    var unwanted: LinkedDocument?
    /// The review mark, the move to Trash and the removal of a link. They have no form of their own, so a banner tells
    /// a failure, also on another page.
    let review = Submission()
    let trash = Submission()
    let removal = Submission()
    /// Whether the item is in Trash, so that its page must not ask for it again while it goes away.
    private(set) var isTrashed = false

    @ObservationIgnored private let workspace: Workspace
    @ObservationIgnored private let banners: Banners?
    @ObservationIgnored private let service: any ItemWriting
    @ObservationIgnored private let id: Item.ID

    init(_ id: Item.ID, in workspace: Workspace, banners: Banners?, service: (any ItemWriting)? = nil) {
        self.id = id
        self.workspace = workspace
        self.banners = banners
        self.service = service ?? workspace.connection
    }

    func change(_ change: StatusChange, of item: Item) async throws {
        do {
            try await service.change(change, of: item, in: workspace.inventory)
        } catch Failure.conflict {
            // The page behind the form shows what has changed. The form stays with what it began with and gets the same
            // answer again, because a new status must not take the place of one that the person has not seen.
            workspace.reload()
            throw Failure.conflict
        }
        workspace.reload()
    }

    func link(_ address: String, title: String) async throws {
        try await service.linkDocument(address, title: title, to: id, in: workspace.inventory)
        workspace.reload()
    }

    func markReviewed() {
        review.run { [service, id, workspace] in
            try await service.markReviewed(id, in: workspace.inventory)
        } onSuccess: { [workspace] in
            workspace.reload()
        } onFailure: { [banners] in
            banners?.show($0.text)
        }
    }

    func remove(_ document: LinkedDocument) {
        removal.run { [service, id, workspace] in
            do {
                try await service.removeDocument(document.id, from: id, in: workspace.inventory)
            } catch Failure.missing {
                // Somebody was faster, or the answer to an earlier try got lost.
            }
        } onSuccess: { [workspace] in
            workspace.reload()
        } onFailure: { [banners] in
            banners?.show($0.text)
        }
    }

    /// `onDone` leaves the page.
    func moveToTrash(onDone: @escaping () -> Void = {}) {
        trash.run { [service, id, workspace] in
            do {
                try await service.moveToTrash(id, in: workspace.inventory)
            } catch Failure.missing {
                // As with a link.
            }
        } onSuccess: { [self] in
            isTrashed = true
            onDone()
            banners?.show(.Item.itemTrashed)
            workspace.reload()
        } onFailure: { [banners] in
            banners?.show($0.text)
        }
    }
}

/// What the page of an item changes on the server.
protocol ItemWriting: Sendable {
    func change(_ change: StatusChange, of item: Item, in inventory: Inventory) async throws
    func markReviewed(_ item: Item.ID, in inventory: Inventory) async throws
    func moveToTrash(_ item: Item.ID, in inventory: Inventory) async throws
    func linkDocument(_ address: String, title: String, to item: Item.ID, in inventory: Inventory) async throws
    func removeDocument(_ document: LinkedDocument.ID, from item: Item.ID, in inventory: Inventory) async throws
}

extension Connection: ItemWriting {}

/// An item changes navigation stacks when the window crosses the two-column threshold.
/// Its forms belong to the inventory window so replacing the page leaves their drafts intact.
@Observable
final class ItemSheets {
    /// A form over the page.
    enum Form: Identifiable {
        /// The item as the person has seen it. Somebody else's change in the meantime refuses the new status.
        case status(Item, ItemActs)
        case move(Item, CloseAction)
        case link(ItemActs)

        var id: String {
            switch self {
            case .status: "status"
            case .move: "move"
            case .link: "link"
            }
        }
    }

    var form: Form?
}

/// The menu in the bar of the page. A person who may only look finds nothing in it that changes something. A test finds
/// an entry by its title, because the system drops the identifier of an entry in a section.
struct ItemPageMenu: View {
    @Environment(ItemSheets.self) private var sheets
    @Environment(\.close) private var close
    @Environment(\.open) private var open
    let acts: ItemActs
    let item: Item?
    let address: URL?
    let canWrite: Bool

    var body: some View {
        Menu {
            if canWrite, let item {
                Button(.Items.changeStatus, systemImage: "checkmark.circle.badge.questionmark") {
                    sheets.form = .status(item, acts)
                }
            }
            if let address {
                ShareLink(item: address) { Label(.Item.shareLink, systemImage: "square.and.arrow.up") }
            }
            if let item {
                Button(.Paper.printLabel, systemImage: "qrcode") { open(.labels(.items([item.id]))) }
                Button(.Paper.itemReport, systemImage: "doc.text") { open(.insurance(.items([item.id]))) }
            }
            if canWrite {
                Section {
                    if acts.canMove, let item {
                        Button(.Bulk.moveToInventory, systemImage: "shippingbox") {
                            sheets.form = .move(item, close)
                        }
                    }
                    Button(.Items.moveToTrash, systemImage: "trash", role: .destructive) { acts.asksForTrash = true }
                }
            }
        } label: {
            if acts.trash.isBusy {
                ProgressView()
            } else {
                Label(.Item.itemActions, systemImage: "ellipsis")
            }
        }
        .disabled(acts.trash.isBusy)
        .accessibilityLabel(Text(.Item.itemActions))
        .accessibilityIdentifier("item-actions")
    }
}

/// Questions that belong to the page.
struct ItemActsLayer: ViewModifier {
    @Environment(\.close) private var close
    @Bindable var acts: ItemActs
    let name: String

    func body(content: Content) -> some View {
        content
            .alert(Text(.Items.moveToTrash), isPresented: $acts.asksForTrash) {
                Button(.Items.moveToTrash, role: .destructive) { acts.moveToTrash { close() } }
                    .accessibilityIdentifier("confirm-trash")
                Button(.Common.cancel, role: .cancel) {}
            } message: {
                Text(.Items.trashItemConfirmation(name))
            }
            .alert(
                Text(.Item.unlinkDocument), isPresented: Binding { acts.unwanted != nil } set: { _ in
                    acts.unwanted = nil
                }, presenting: acts.unwanted
            ) { document in
                Button(.Item.unlinkDocument, role: .destructive) { acts.remove(document) }
                    .accessibilityIdentifier("confirm-unlink")
                Button(.Common.cancel, role: .cancel) {}
            } message: { _ in
                Text(.Item.unlinkDocumentConfirmation)
            }
    }
}

/// Says that an item waits for a review, and takes the mark away.
struct ReviewSection: View {
    let acts: ItemActs

    var body: some View {
        PageSection {
            VStack(alignment: .leading, spacing: 10) {
                Label(.Item.itemNeedsReview, systemImage: "exclamationmark.circle")
                Button(action: acts.markReviewed) {
                    Text(.Item.markReviewed)
                        .opacity(acts.review.isBusy ? 0 : 1)
                        .overlay { if acts.review.isBusy { ProgressView() } }
                }
                .buttonStyle(.bordered)
                .disabled(acts.review.isBusy)
                .accessibilityIdentifier("mark-reviewed")
            }
            .pageRow()
        }
    }
}
