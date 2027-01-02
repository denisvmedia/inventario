import InventarioCore
import SwiftUI

/// One tab: its root and the pages that open from it.
///
/// In a wide window all of them share the row of the tabs. The name of the inventory is at its leading edge, and the
/// account button at the trailing one. When the tabs are in the sidebar, both are at its top.
struct TabStack<Root: View>: View {
    @Environment(\.verticalSizeClass) private var height
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(Banners.self) private var banners: Banners?
    @State private var size = CGSize.zero
    @State private var insets = EdgeInsets()
    @State private var topRow = TopRow()
    @Namespace private var covers
    let tab: AppTab
    let workspace: Workspace
    let navigator: Navigator
    /// The distance between the top of the window and its safe area.
    let windowTop: CGFloat
    @ViewBuilder let root: Root

    var body: some View {
        let layout = layout
        NavigationStack(path: path) {
            root
                .actions(of: .root(tab), in: navigator)
                .navigationDestination(for: Navigator.Step.self, destination: page)
        }
        .environment(\.covers, covers)
        .environment(\.frameLayout, layout)
        .pageBackground()
        .overlay(alignment: .top) {
            if layout.hasTabsOnTop {
                row(layout)
                    .padding(.top, windowTop)
                    .ignoresSafeArea(edges: .top)
                    // VoiceOver sorts what is in one page by its place. This row is in none, and it would come after
                    // the last row of the list.
                    .accessibilitySortPriority(1)
            }
        }
        .actions(of: .root(tab), in: navigator)
        .environment(\.topRow, topRow)
        // A keyboard in a sheet can shrink the tab during rotation. Measure behind the keyboard so that the page below
        // the sheet keeps its form.
        .background {
            Color.clear
                .onGeometryChange(for: CGSize.self, of: \.size) { size = $0 }
                .ignoresSafeArea(.keyboard)
        }
        .onGeometryChange(for: EdgeInsets.self, of: \.safeAreaInsets) { insets = $0 }
        .onChange(of: bannerRoom, initial: true) { tellBanners() }
        .onChange(of: navigator.tab) { tellBanners() }
    }

    private var layout: FrameLayout {
        FrameLayout(
            size: size, windowTop: windowTop, top: insets.top, tabsWidth: AppTab.rowWidth, isLow: height == .compact,
            isLargeText: typeSize.isAccessibilitySize, hasScanButton: tab == .items && workspace.canWrite
        )
    }

    private var isAtRoot: Bool { navigator.path(of: tab).isEmpty }

    private var path: Binding<[Navigator.Step]> {
        Binding { navigator.steps(of: tab) } set: { navigator.setSteps($0, of: tab) }
    }

    /// The tabs are in the middle of this row. Each button is in a container of its own, or the number on the badge of
    /// the tab would become its value. One container for the row would cover the buttons of the page.
    private func row(_ layout: FrameLayout) -> some View {
        HStack(spacing: 0) {
            InventoryButton()
                .accessibilityElement(children: .contain)
                .frame(maxWidth: layout.nameWidth, alignment: .leading)
                .frame(height: BarSize.row, alignment: .top)
                .padding(.leading, BarSize.margin)
            Spacer(minLength: 0)
            // The button that ends a selection takes its place.
            if !isAtRoot || !topRow.isSelecting {
                AccountButton(isNextToInventory: true)
                    .accessibilityElement(children: .contain)
                    .glassEffect(.regular.interactive(), in: .circle)
                    .frame(height: BarSize.row, alignment: .top)
                    .padding(.trailing, BarSize.margin)
            }
        }
    }

    private func page(_ step: Navigator.Step) -> some View {
        RouteView(step.route, in: workspace)
            .modifier(OpenFromCover(item: itemFromList(step), covers: covers))
            .actions(of: .step(tab, step), in: navigator)
            .environment(\.depth, step.depth)
    }

    /// The item of a page that opens from a list with its cover.
    private func itemFromList(_ step: Navigator.Step) -> String? {
        guard case .item(let id) = step.route else { return nil }
        let before = navigator.path(of: tab).prefix(step.depth - 1).last
        return before?.hasCovers ?? (tab == .items) ? id : nil
    }

    /// The height of what a banner must not cover.
    private var bannerRoom: CGFloat {
        let hasButton = (layout.hasScanButton || tab == .files && workspace.canWrite) && isAtRoot
        return insets.bottom + (hasButton ? ScanButton.size + 12 : 0)
    }

    private func tellBanners() {
        if navigator.tab == tab { banners?.bottom = bannerRoom }
    }
}

/// The page of an item opens out of its cover in the list, and goes back into it.
private struct OpenFromCover: ViewModifier {
    let item: String?
    let covers: Namespace.ID

    func body(content: Content) -> some View {
        if let item { content.navigationTransition(.zoom(sourceID: item, in: covers)) } else { content }
    }
}
