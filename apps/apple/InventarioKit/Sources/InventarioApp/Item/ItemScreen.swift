import InventarioCore
import SwiftUI

/// An item: next to its list on a wide window, and a page of its own everywhere else.
struct ItemScreen: View {
    @Environment(\.openURL) private var openURL
    @Environment(Banners.self) private var banners: Banners?
    @State private var model = Once<ItemModel>()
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
                id, opened: workspace.items.opened, in: workspace.inventory, service: workspace.connection
            )
        }
        content(model)
            .navigationTitle(Text(verbatim: model.summary?.name ?? ""))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .principal) {
                    Text(verbatim: model.summary?.name ?? "")
                        .font(.headline)
                        .lineLimit(1)
                        .opacity(isNameHidden ? 1 : 0)
                        .animation(.default, value: isNameHidden)
                        .accessibilityHidden(!isNameHidden)
                }
                if let address, !model.isGone {
                    ToolbarItem(placement: .topBarTrailing) {
                        ShareLink(item: address) { Label(.Item.shareLink, systemImage: "square.and.arrow.up") }
                            .accessibilityIdentifier("share-link")
                    }
                }
            }
            .environment(\.openWeb, OpenWebAction(openURL: openURL, banners: banners))
            .task(id: workspace.version) {
                await model.load(workspace.version)
                if let failure = model.failure { workspace.missed(failure) }
            }
    }

    @ViewBuilder private func content(_ model: ItemModel) -> some View {
        if model.isGone {
            GonePage()
        } else if let summary = model.summary {
            GeometryReader { place in
                let insets = place.safeAreaInsets
                ItemContent(
                    model: model, summary: summary, workspace: workspace,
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
