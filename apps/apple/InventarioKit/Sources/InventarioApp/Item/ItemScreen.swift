import InventarioCore
import SwiftUI

/// The page of an item. It is the same one from every list. In a wide window its actions are at the leading edge, and
/// the button that closes it is alone at the trailing one.
struct ItemScreen: View {
    @Environment(\.open) private var open
    @Environment(\.close) private var close
    @Environment(\.openURL) private var openURL
    @Environment(\.frameLayout) private var layout
    @Environment(Banners.self) private var banners: Banners?
    @State private var model = Once<ItemModel>()
    @State private var acts = Once<ItemActs>()
    @Environment(CareActs.self) private var care
    /// Whether the name has moved up behind the navigation bar, which shows it then.
    @State private var isNameHidden = false
    private let workspace: Workspace
    private let id: String

    init(_ workspace: Workspace, id: String) {
        self.workspace = workspace
        self.id = id
    }

    private var attaching: Attaching { open.state(initial: Attaching()).value }

    var body: some View {
        let model = model.value {
            ItemModel(
                id, opened: workspace.items.opened, in: workspace.inventory, service: workspace.connection,
                missed: workspace.missed
            )
        }
        let acts = acts.value { ItemActs(id, in: workspace, banners: banners) }
        content(model, acts, care)
            .navigationTitle(Text(verbatim: model.summary?.name ?? ""))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .principal) {
                    // Keep the principal slot while the heading is in view. An invisible copy
                    // would still take space and participate in Dynamic Type layout.
                    ZStack {
                        Color.clear.frame(width: 1, height: 1).accessibilityHidden(true)
                        if isNameHidden {
                            Text(verbatim: model.summary?.name ?? "")
                                .font(.headline)
                                .lineLimit(1)
                                .transition(.opacity)
                        }
                    }
                    .animation(.default, value: isNameHidden)
                }
                if model.summary != nil, !model.isGone { tools(model, acts) }
                if layout.isWide {
                    ToolbarItem(placement: .topBarTrailing) {
                        Button(.Common.close, systemImage: "xmark") { close() }
                            .keyboardShortcut(.cancelAction)
                            .accessibilityIdentifier("close-item")
                    }
                }
            }
            .navigationBarBackButtonHidden(layout.isWide)
            .modifier(ItemActsLayer(acts: acts, name: model.summary?.name ?? ""))
            .environment(\.openWeb, OpenWebAction(openURL: openURL, banners: banners))
            .task(id: workspace.version) {
                guard !acts.isTrashed else { return }
                await model.load(workspace.version)
            }
    }

    @ToolbarContentBuilder private func tools(_ model: ItemModel, _ acts: ItemActs) -> some ToolbarContent {
        let edge: ToolbarItemPlacement = layout.isWide ? .topBarLeading : .topBarTrailing
        // In a wide window it is the first one, so that it stays in its place.
        if workspace.canWrite, layout.isWide { editButton(edge) }
        // Without a photo, a narrow bar leaves it to the section of the files.
        if workspace.canWrite, layout.isWide || !model.photos.isEmpty {
            ToolbarItem(placement: edge) {
                AttachMenu(attaching: attaching) { Label(.Uploads.addPhoto, systemImage: "photo.badge.plus") }
                    .accessibilityIdentifier("add-photo")
            }
        }
        if workspace.canWrite, !layout.isWide { editButton(edge) }
        ToolbarItem(placement: edge) {
            ItemPageMenu(acts: acts, item: model.item, address: address, canWrite: workspace.canWrite)
        }
    }

    private func editButton(_ edge: ToolbarItemPlacement) -> some ToolbarContent {
        ToolbarItem(placement: edge) {
            Button(.Form.edit, systemImage: "pencil") { open(.editItem(id: id)) }
                .accessibilityIdentifier("edit-item")
        }
    }

    @ViewBuilder private func content(_ model: ItemModel, _ acts: ItemActs, _ care: CareActs) -> some View {
        if model.isGone {
            GonePage()
        } else if let summary = model.summary {
            GeometryReader { place in
                let insets = place.safeAreaInsets
                ItemContent(
                    model: model, summary: summary, workspace: workspace, acts: acts, attaching: attaching,
                    care: care,
                    size: CGSize(
                        width: place.size.width + insets.leading + insets.trailing,
                        height: place.size.height + insets.top + insets.bottom
                    ),
                    insets: insets, isNameHidden: $isNameHidden
                )
            }
            .refreshable {
                workspace.reload()
                await model.finish(workspace.version)
            }
        } else {
            ZStack {
                Color.brandBackground.ignoresSafeArea()
                if let failure = model.failure {
                    FailureRow(failure) { workspace.reload() }
                } else {
                    ProgressLine()
                }
            }
        }
    }

    /// The page of the item in the web app.
    private var address: URL? {
        try? workspace.connection.endpoint.site(["g", workspace.inventory.slug, "commodities", id])
    }
}
