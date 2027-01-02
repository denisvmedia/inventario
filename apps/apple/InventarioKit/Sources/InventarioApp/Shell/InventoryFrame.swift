import InventarioCore
import SwiftUI

/// An open inventory: its five tabs, and the sheets and covers over them. The tabs are at the bottom of a narrow window
/// and in the top row of a wide one, where the person can also show them in a sidebar.
struct InventoryFrame: View {
    @Environment(Home.self) private var home: Home?
    @Environment(Person.self) private var person: Person?
    @Environment(\.isCovered) private var isCovered
    @Environment(Banners.self) private var banners: Banners?
    @State private var care = Once<CareActs>()
    @State private var windowTop: CGFloat = 0
    let workspace: Workspace
    let navigator: Navigator
    let uploads: Uploads
    let sidebar: SidebarKeeper.Choice
    @State var sheets = ItemSheets()

    var body: some View {
        let attachment = itemAttachment
        let care = care.value { CareActs(in: workspace, banners: banners) }
        TabView(selection: Binding { navigator.tab } set: { navigator.choose($0) }) {
            ForEach(AppTab.allCases) { tab in
                let count = badge(of: tab)
                Tab(value: tab) {
                    TabStack(tab: tab, workspace: workspace, navigator: navigator, windowTop: windowTop) {
                        root(of: tab)
                    }
                    .background { SidebarKeeper(choice: sidebar) }
                } label: {
                    Label { Text(tab.title) } icon: { Image(systemName: tab.symbol) }
                }
                .badge(count)
                // A visible badge on iOS 26 can leave the tab's accessibility value empty.
                .accessibilityValue(count ?? Text(verbatim: ""), isEnabled: count != nil)
            }
        }
        .tabViewStyle(.sidebarAdaptable)
        .defaultAdaptableTabBarPlacement(.tabBar)
        .tabViewSidebarHeader { sidebarHeader }
        .tabBarMinimizeBehavior(.onScrollDown)
        .onGeometryChange(for: CGFloat.self, of: \.safeAreaInsets.top) { windowTop = $0 }
        .focusedSceneValue(
            \.inventoryHome, isCovered || home?.isChoosing == true || navigator.modal != nil ||
                sheets.form != nil || care.form != nil || attachment?.attaching.isActive == true ? nil : home
        )
        .background {
            if let attachment {
                Color.clear
                    .attaches(attachment.attaching, to: attachment.target, in: workspace)
                    .id(attachment.target)
            }
        }
        .environment(sheets)
        .environment(care)
        .sheet(item: $sheets.form, content: itemForm)
        .modifier(CareLayer(acts: care, workspace: workspace))
        .modifier(ModalLayer(workspace: workspace, navigator: navigator))
        .task(id: workspace.version) { await workspace.loadLists() }
        .modifier(UploadNews(uploads: uploads, workspace: workspace))
        .environment(\.returns, navigator.returns)
    }

    /// When the window turns, the system builds the sidebar again without the objects in the environment of the tabs.
    /// A view that needs one would end the app then, so this hands them over.
    @ViewBuilder private var sidebarHeader: some View {
        if let home {
            HStack(spacing: 12) {
                InventoryButton().frame(maxWidth: .infinity, alignment: .leading)
                AccountButton(isNextToInventory: true)
            }
            .environment(home)
            .environment(person)
        }
    }

    /// The camera and the pickers of the open item are around the tabs, so they stay when its page is built again.
    private var itemAttachment: (attaching: Attaching, target: UploadTarget)? {
        guard let step = navigator.steps(of: navigator.tab).last, case .item(let id) = step.route else { return nil }
        let page = Navigator.Page.step(navigator.tab, step)
        return (navigator.state(of: page, initial: Attaching()).value, workspace.target(id))
    }

    @ViewBuilder private func itemForm(_ form: ItemSheets.Form) -> some View {
        switch form {
        case .status(let item, let acts):
            StatusSheet(item, currency: workspace.inventory.currency) { try await acts.change($0, of: item) }
        case .move(let item, let close):
            BulkSheet(task: .inventory, items: [item.summary], workspace: workspace)
                .environment(\.close, close)
        case .link(let acts):
            LinkSheet { try await acts.link($0, title: $1) }
        }
    }

    @ViewBuilder private func root(of tab: AppTab) -> some View {
        switch tab {
        case .items: ItemsScreen(workspace)
        case .places: PlacesScreen(workspace)
        case .activity: ActivityScreen(workspace)
        case .files: FilesScreen(workspace)
        case .inbox: InboxScreen(workspace)
        }
    }

    private func badge(of tab: AppTab) -> Text? {
        switch tab {
        case .inbox: Self.badge(workspace.inboxCount)
        case .files: Self.badge(uploads.failed(in: workspace))
        default: nil
        }
    }

    /// Nil for zero, and "99+" for more than two digits.
    static func badge(_ count: Int) -> Text? {
        count > 0 ? Text(verbatim: min(count, 99).formatted() + (count > 99 ? "+" : "")) : nil
    }
}

extension EnvironmentValues {
    /// How often the person has tapped each tab while its root was in sight. A root can react to it with `onChange`.
    @Entry var returns: [AppTab: Int] = [:]
}

/// The sheet or the cover of the navigator.
struct ModalLayer: ViewModifier {
    @Namespace private var files
    let workspace: Workspace
    let navigator: Navigator

    func body(content: Content) -> some View {
        content
            .environment(\.viewerSpace, space)
            .sheet(item: modal(.sheet), onDismiss: navigator.modalClosed, content: page)
            .fullScreenCover(item: modal(.cover), onDismiss: navigator.modalClosed, content: page)
    }

    private var space: ViewerSpace { ViewerSpace(sources: workspace.items.sources, names: files) }

    private func modal(_ presentation: Route.Presentation) -> Binding<Navigator.Modal?> {
        Binding {
            navigator.modal.flatMap { $0.route.presentation == presentation ? $0 : nil }
        } set: { new in
            if new == nil, let modal = navigator.modal { navigator.close(.modal(modal.id)) }
        }
    }

    private func page(_ modal: Navigator.Modal) -> some View {
        Group {
            if case .viewer = modal.route {
                // Its bars are its own.
                RouteView(modal.route, in: workspace)
                    .modifier(ViewerTransition(space: space))
            } else {
                NavigationStack { RouteView(modal.route, in: workspace) }
            }
        }
        .actions(of: .modal(modal.id), in: navigator)
    }
}
