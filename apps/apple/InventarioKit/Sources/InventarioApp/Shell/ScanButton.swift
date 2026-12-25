import SwiftUI

/// Puts the scan button over the lower corner of a list, and leaves room below the last row.
struct ScanButtonBelow: ViewModifier {
    /// The distance between the button and the bar with the tabs.
    private static let gap: CGFloat = 12

    @Environment(\.frameLayout) private var layout
    @State private var tabBar = TabBarWatch()

    func body(content: Content) -> some View {
        content
            // The bar shrinks and grows some time after the list has moved. A list does not report the end of a scroll.
            .onScrollGeometryChange(for: Int.self) { Int($0.contentOffset.y / 24) } action: { _, _ in
                tabBar.lookSoon()
            }
            .contentMargins(.bottom, ScanButton.size + 2 * Self.gap, for: .scrollContent)
            .overlay {
                // The keyboard covers the button, as it covers the tabs.
                Color.clear.overlay(alignment: .bottomTrailing) { button }.ignoresSafeArea(.keyboard)
            }
            .background { TabBarFinder(watch: tabBar) }
            .onAppear { tabBar.lookSoon() }
            .onChange(of: layout) { tabBar.lookSoon() }
    }

    private var button: some View {
        ScanButton()
            .padding(.trailing, layout.isWide ? 20 : 21)
            // The center comes to the center of the small bar. An offset would move the picture only, and VoiceOver
            // would press what is below it.
            .padding(.bottom, tabBar.shrunkCenter.map { -$0 - ScanButton.size / 2 } ?? Self.gap)
            .animation(.snappy, value: tabBar.shrunkCenter)
    }
}

extension EnvironmentValues {
    /// The area that a list shows. A new item begins there. Empty for a list of several.
    @Entry var newItemArea = ""
}

/// Opens the camera. A long press offers the form without the camera, too.
struct ScanButton: View {
    static let size: CGFloat = 58

    @Environment(\.open) private var open
    @Environment(\.newItemArea) private var area

    var body: some View {
        Menu {
            Button(.Shell.scanItem, systemImage: "camera") { open(.scan) }
                .accessibilityIdentifier("scan-item")
            Button(.Shell.byHand, systemImage: "square.and.pencil") { addItem() }
                .accessibilityIdentifier("add-by-hand")
        } label: {
            Image(systemName: "camera.fill")
                .font(.system(size: 22, weight: .semibold))
                .foregroundStyle(.brandOnAccent)
                .frame(width: Self.size, height: Self.size)
                .contentShape(.circle)
        } primaryAction: {
            open(.scan)
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .glassEffect(.regular.tint(.accentColor).interactive(), in: .circle)
        .accessibilityLabel(Text(.Shell.scanItem))
        .accessibilityAction(named: Text(.Shell.addItem)) { addItem() }
        .accessibilityShowsLargeContentViewer { Label(.Shell.scanItem, systemImage: "camera") }
        .accessibilityIdentifier("scan")
    }

    private func addItem() {
        open(.newItem(NewItem(area: area.isEmpty ? nil : area)))
    }
}

/// Knows whether the bar with the tabs is small now.
///
/// SwiftUI makes the bar small when a list scrolls, but it tells nobody, and neither the safe area nor a layout guide
/// changes. A small bar takes touches only at its leading edge, so this asks the bar whether it takes one in the
/// middle. Without a bar, and with one that answers in another way, the button stays above it, where it covers nothing.
@Observable
final class TabBarWatch {
    /// How far the center of the small bar is below the top of the large one. Nil for a large bar.
    private(set) var shrunkCenter: CGFloat?
    @ObservationIgnored fileprivate weak var view: UIView?
    @ObservationIgnored private var later: Task<Void, Never>?

    func look() {
        let center = Self.shrunkCenter(of: view?.window.flatMap(Self.tabBar))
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

    private static func shrunkCenter(of bar: UITabBar?) -> CGFloat? {
        guard let bar, !bar.isHidden, bar.bounds.width > 0 else { return nil }
        // The row of the tabs is above the home indicator, and it is lower on an iPhone on its side.
        let center = (bar.bounds.height - bar.safeAreaInsets.bottom + 13) / 2
        return bar.hitTest(CGPoint(x: bar.bounds.midX, y: center), with: nil) == nil ? center : nil
    }

    private static func tabBar(in view: UIView) -> UITabBar? {
        if let bar = view as? UITabBar { return bar }
        for child in view.subviews {
            if let bar = tabBar(in: child) { return bar }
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
