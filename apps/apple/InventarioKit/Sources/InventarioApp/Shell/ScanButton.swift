import SwiftUI

/// Puts a round button over the lower corner of a list, and leaves room below the last row.
struct ButtonBelow: ViewModifier {
    /// The distance between the button and the bar with the tabs.
    private static let gap: CGFloat = 12

    @Environment(\.frameLayout) private var layout
    @State private var tabBar = TabBarWatch()
    let button: AnyView

    func body(content: Content) -> some View {
        content
            // The bar shrinks and grows some time after the list has moved. A list does not report the end of a scroll.
            .onScrollGeometryChange(for: Int.self) { Int($0.contentOffset.y / 24) } action: { _, _ in
                look()
            }
            .contentMargins(.bottom, ScanButton.size + 2 * Self.gap, for: .scrollContent)
            .overlay {
                // The keyboard covers the button, as it covers the tabs.
                Color.clear.overlay(alignment: .bottomTrailing) { placed }.ignoresSafeArea(.keyboard)
            }
            .background { TabBarFinder(watch: tabBar) }
            .onAppear(perform: look)
            .onChange(of: layout, look)
    }

    /// In a wide window the tabs are at the top or in the sidebar.
    private func look() {
        // On iOS 26 the minimized tab bar can still intercept taps beside it after scrolling.
        // Keep the action inside the list's safe area there, including for VoiceOver.
        if #available(iOS 27, *), !layout.isWide {
            tabBar.lookSoon()
        } else {
            tabBar.rest()
        }
    }

    private var placed: some View {
        button
            .padding(.trailing, layout.isWide ? 20 : ScanButton.margin)
            // The center comes to the center of the small bar. An offset would move the picture only, and VoiceOver
            // would press what is below it.
            .padding(.bottom, tabBar.shrunkCenter.map { -$0 - ScanButton.size / 2 } ?? Self.gap)
            .animation(.snappy, value: tabBar.shrunkCenter)
    }
}

/// The symbol of a round button over the lower corner of a list.
struct CornerSymbol: View {
    let name: String

    var body: some View {
        Image(systemName: name)
            .font(.system(size: 22, weight: .semibold))
            .foregroundStyle(.brandOnAccent)
            .frame(width: ScanButton.size, height: ScanButton.size)
            .contentShape(.circle)
    }
}

extension EnvironmentValues {
    /// The area that a list shows. A new item begins there. Empty for a list of several.
    @Entry var newItemArea = ""
}

/// Opens the camera. A long press offers the form without the camera, too.
struct ScanButton: View {
    static let size: CGFloat = 58
    /// The distance to the edge of a narrow window, which the small bar with the tabs also has.
    static let margin: CGFloat = 21

    @Environment(\.open) private var open
    @Environment(\.newItemArea) private var area

    var body: some View {
        Menu {
            Button(.Shell.scanItem, systemImage: "camera") { scan() }
                .accessibilityIdentifier("scan-item")
            Button(.Shell.byHand, systemImage: "square.and.pencil") { addItem() }
                .accessibilityIdentifier("add-by-hand")
        } label: {
            CornerSymbol(name: "camera.fill")
        } primaryAction: {
            scan()
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .glassEffect(.regular.tint(.accentColor).interactive(), in: .circle)
        .hoverEffect(.highlight)
        .accessibilityLabel(Text(.Shell.scanItem))
        .accessibilityAction(named: Text(.Shell.addItem)) { addItem() }
        .accessibilityShowsLargeContentViewer { Label(.Shell.scanItem, systemImage: "camera") }
        .accessibilityIdentifier("scan")
    }

    private func scan() { open(.scan(area: area.isEmpty ? nil : area)) }

    private func addItem() { open(.newItem(NewItem(area: area.isEmpty ? nil : area))) }
}

/// Knows whether the bar with the tabs is small now.
///
/// SwiftUI makes the bar small when a list scrolls, but it tells nobody, and neither the safe area nor a layout guide
/// changes. A small bar takes touches only at its leading edge, so this asks the bar whether it takes one there, and
/// none in the middle and none at the place of the button. Without a bar, and with one that answers in another way, the
/// button stays above it, where it covers nothing.
@Observable
final class TabBarWatch {
    /// How far the center of the small bar is below the top of the large one. Nil for a large bar.
    private(set) var shrunkCenter: CGFloat?
    @ObservationIgnored fileprivate weak var view: UIView?
    @ObservationIgnored private weak var bar: UITabBar?
    @ObservationIgnored private var later: Task<Void, Never>?

    func look() {
        if bar?.window == nil { bar = Self.tabBar(around: view) }
        show(bar.flatMap(Self.shrunkCenter))
    }

    /// For a window without a bar at the bottom.
    func rest() {
        later?.cancel()
        show(nil)
    }

    private func show(_ center: CGFloat?) {
        if center != shrunkCenter { shrunkCenter = center }
    }

    /// Looks now and for two more seconds. The bar can be late on a slow device.
    func lookSoon() {
        look()
        later?.cancel()
        later = Task {
            for _ in 0..<10 {
                guard (try? await Task.sleep(for: .milliseconds(200))) != nil else { return }
                look()
            }
        }
    }

    static func shrunkCenter(of bar: UITabBar) -> CGFloat? {
        guard !bar.isHidden else { return nil }
        // The row of the tabs is above the home indicator, and it is lower on an iPhone on its side.
        let center = (bar.bounds.height - bar.safeAreaInsets.bottom + 13) / 2
        func takesTouch(_ place: CGFloat) -> Bool { bar.hitTest(CGPoint(x: place, y: center), with: nil) != nil }
        // The small bar is as far from its edge as the button, but it does not keep to the safe area.
        let edge = ScanButton.margin + ScanButton.size / 2
        let isSmall = takesTouch(bar.bounds.minX + edge) && !takesTouch(bar.bounds.midX)
            && !takesTouch(bar.bounds.maxX - bar.safeAreaInsets.right - edge)
        return isSmall ? center : nil
    }

    /// The bar of the tab that `view` is in.
    private static func tabBar(around view: UIView?) -> UITabBar? {
        var responder: UIResponder? = view
        while let next = responder {
            if let controller = next as? UITabBarController { return controller.tabBar }
            responder = next.next
        }
        return nil
    }
}

private struct TabBarFinder: UIViewRepresentable {
    let watch: TabBarWatch

    func makeUIView(context: Context) -> UIView {
        let view = UIView()
        view.isUserInteractionEnabled = false
        watch.view = view
        return view
    }

    func updateUIView(_ view: UIView, context: Context) {}
}
