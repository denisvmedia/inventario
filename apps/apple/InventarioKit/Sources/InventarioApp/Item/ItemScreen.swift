import InventarioCore
import SwiftUI

/// An item: next to its list on a wide window, and a page of its own everywhere else.
struct ItemScreen: View {
    @Environment(\.open) private var open
    @Environment(\.openURL) private var openURL
    @Environment(Banners.self) private var banners: Banners?
    @State private var model = Once<ItemModel>()
    @State private var acts = Once<ItemActs>()
    @State private var attaching = Attaching()
    @State private var care = Once<CareActs>()
    /// Whether the name has moved up behind the navigation bar, which shows it then.
    @State private var isNameHidden = false
    private let workspace: Workspace
    private let id: String

    init(_ workspace: Workspace, id: String) {
        self.workspace = workspace
        self.id = id
    }

    var body: some View {
        let model = model.value {
            ItemModel(
                id, opened: workspace.items.opened, in: workspace.inventory, service: workspace.connection,
                missed: workspace.missed
            )
        }
        let acts = acts.value { ItemActs(id, in: workspace, banners: banners) }
        let care = care.value { CareActs(in: workspace, banners: banners) }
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
                if model.summary != nil, !model.isGone {
                    // Without a photo there is room for it in the section of the files only.
                    if workspace.canWrite, !model.photos.isEmpty {
                        ToolbarItem(placement: .topBarTrailing) {
                            AttachMenu(attaching: attaching) {
                                Label(.Uploads.addPhoto, systemImage: "photo.badge.plus")
                            }
                            .accessibilityIdentifier("add-photo")
                        }
                    }
                    if workspace.canWrite {
                        ToolbarItem(placement: .topBarTrailing) {
                            Button(.Form.edit, systemImage: "pencil") { open(.editItem(id: id)) }
                                .accessibilityIdentifier("edit-item")
                        }
                    }
                    ToolbarItem(placement: .topBarTrailing) {
                        ItemPageMenu(acts: acts, item: model.item, address: address, canWrite: workspace.canWrite)
                    }
                }
            }
            .modifier(ItemActsLayer(acts: acts, name: model.summary?.name ?? "", workspace: workspace))
            .attaches(attaching, to: workspace.target(id), in: workspace)
            .modifier(CareLayer(acts: care, workspace: workspace))
            .environment(\.openWeb, OpenWebAction(openURL: openURL, banners: banners))
            .task(id: workspace.version) {
                guard !acts.isTrashed else { return }
                await model.load(workspace.version)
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
