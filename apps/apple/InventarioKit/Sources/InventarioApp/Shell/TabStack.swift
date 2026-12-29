import InventarioCore
import SwiftUI

/// One tab: its root and the pages that open from it. On a wide window, an item that opens from an item list stands
/// next to the list, in a card with a path of its own. On a narrow one it is the next page. Both show the same path of
/// the navigator, so nothing is lost when the window changes its size.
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
        let split = layout.hasTwoColumns ? navigator.itemBesideList(of: tab) : nil
        HStack(spacing: 0) {
            NavigationStack(path: path(to: split)) {
                root
                    .actions(of: .root(tab), in: navigator)
                    .navigationDestination(for: Navigator.Step.self, destination: page)
            }
            .frame(width: split == nil ? nil : layout.listWidth)
            .environment(\.covers, layout.hasTwoColumns ? nil : covers)
            .environment(\.frameLayout, layout.narrowed(split != nil))
            .environment(\.openItem, split.flatMap(item))
            if let split, let step = navigator.steps(of: tab, from: split, to: split + 1).first {
                card(step, split)
                    .environment(\.frameLayout, layout)
                    .transition(.move(edge: .trailing).combined(with: .opacity))
            }
        }
        .pageBackground()
        .overlay(alignment: .topTrailing) {
            if layout.isWide, topRow.isUsed {
                TopButtons(filter: topRow.filter) { EmptyView() }
                    .padding(.top, windowTop)
                    .ignoresSafeArea(edges: .top)
                    // VoiceOver sorts what is in one page by its place. These buttons are in none, and they would come
                    // after the last row of the list.
                    .accessibilitySortPriority(1)
            }
        }
        .actions(of: .root(tab), in: navigator)
        .environment(\.topRow, topRow)
        // A keyboard in a sheet can temporarily shrink the tab below the split threshold during
        // rotation. Measure behind the keyboard so the sheet keeps its presenting navigation stack.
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

    private func item(at index: Int) -> String? {
        if case .item(let id) = navigator.path(of: tab)[index] { id } else { nil }
    }

    private func path(from start: Int = 0, to end: Int?) -> Binding<[Navigator.Step]> {
        Binding {
            navigator.steps(of: tab, from: start, to: end)
        } set: {
            navigator.setSteps($0, of: tab, from: start, to: end)
        }
    }

    private func page(_ step: Navigator.Step) -> some View {
        RouteView(step.route, in: workspace)
            .modifier(OpenFromCover(item: layout.hasTwoColumns ? nil : itemFromList(step), covers: covers))
            .actions(of: .step(tab, step), in: navigator)
            .environment(\.depth, step.depth)
    }

    /// The item of a page that opens from a list with its cover.
    private func itemFromList(_ step: Navigator.Step) -> String? {
        guard case .item(let id) = step.route else { return nil }
        let before = navigator.path(of: tab).prefix(step.depth - 1).last
        return before?.isItemList ?? (tab == .items) ? id : nil
    }

    /// The item next to the list. The row with the tabs and the buttons stays free above it.
    private func card(_ step: Navigator.Step, _ split: Int) -> some View {
        NavigationStack(path: path(from: split + 1, to: nil)) {
            page(step)
                .id(step)
                .toolbar {
                    ToolbarItem(placement: .topBarLeading) {
                        Button {
                            withAnimation { navigator.close(.step(tab, step)) }
                        } label: {
                            Label { Text(.Common.close) } icon: { Image(systemName: "xmark") }
                        }
                        .accessibilityIdentifier("close-item")
                    }
                }
                .navigationDestination(for: Navigator.Step.self, destination: page)
        }
        .clipShape(.rect(cornerRadius: 28))
        .shadow(color: .black.opacity(0.12), radius: 12, y: 4)
        .padding(.leading, 4)
        .padding(.trailing, BarSize.margin)
        .padding(.bottom, 4)
        .padding(.top, windowTop + BarSize.row + 6)
        .ignoresSafeArea(edges: .top)
    }

    /// The height of what a banner must not cover.
    private var bannerRoom: CGFloat {
        let hasButton = (layout.hasScanButton || tab == .files && workspace.canWrite) && navigator.path(of: tab).isEmpty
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

extension FrameLayout {
    fileprivate func narrowed(_ isNarrowed: Bool) -> FrameLayout {
        var layout = self
        layout.isNarrowed = isNarrowed
        return layout
    }
}
