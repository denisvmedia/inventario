import SwiftUI
import Testing
import UIKit

@testable import InventarioApp

/// Runs inside the app, because only a window has the recognizer of iOS that a pull must not reach.
@MainActor
struct PullToRefreshTests {
    @Observable
    final class Pages {
        var path: [String] = []
        var areShown = false
    }

    private struct Sample: View {
        @Namespace private var covers
        @Bindable var pages: Pages

        var body: some View {
            NavigationStack(path: $pages.path) {
                Color.red
                    .frame(width: 100, height: 100)
                    .matchedTransitionSource(id: "1", in: covers)
                    .navigationDestination(for: String.self) { _ in
                        ScrollView { Color.blue.frame(height: 2000) }
                            .navigationTransition(.zoom(sourceID: "1", in: covers))
                    }
            }
            .onAppear { pages.areShown = true }
        }
    }

    /// A touch that is where the test says.
    private final class Finger: UITouch {
        var place = CGPoint.zero
        override func location(in view: UIView?) -> CGPoint { place }
    }

    private func views(in view: UIView) -> [UIView] { [view] + view.subviews.flatMap(views) }

    private func zoom(in view: UIView) -> UIGestureRecognizer? {
        views(in: view).lazy.flatMap { $0.gestureRecognizers ?? [] }.first { $0.name == PullToRefresh.Watch.zoom }
    }

    /// iOS names its recognizer, and another version could change that. Then a pull would close the page. SwiftUI adds
    /// a recognizer only when a touch comes, so the test adds one itself.
    @Test(.timeLimit(.minutes(5)))
    func aMovementDownEndsTheZoom() async throws {
        let pages = Pages()
        let window = try HostedWindow(Sample(pages: pages))
        defer { window.close() }
        try await wait { pages.areShown }
        pages.path = ["1"]
        try await wait { zoom(in: window.window) != nil }
        let zoom = try #require(zoom(in: window.window))
        let page = try #require(zoom.view.map(views)?.lazy.compactMap { $0 as? UIScrollView }.first)
        let watch = PullToRefresh.Watch()
        page.addGestureRecognizer(watch)
        #expect(watch.shouldBeRequiredToFail(by: zoom))

        var stops = 0
        let watching = zoom.observe(\.isEnabled, options: .new) { _, change in
            if change.newValue == false { MainActor.assumeIsolated { stops += 1 } }
        }
        defer { watching.invalidate() }
        /// The ways of a finger from its start, and whether they are a pull.
        let ways: [([CGPoint], Bool)] = [
            ([CGPoint(x: 0, y: 4), CGPoint(x: 1, y: 30)], true),
            // A finger seldom starts exactly straight.
            ([CGPoint(x: 3, y: 1), CGPoint(x: 5, y: 9)], true),
            ([CGPoint(x: 1, y: 3), CGPoint(x: 25, y: 6)], false),
            ([CGPoint(x: 0, y: -20)], false),
            // This is a tap.
            ([CGPoint(x: 0, y: 6)], false)
        ]
        for (way, isPull) in ways {
            stops = 0
            let finger = Finger()
            watch.touchesBegan([finger], with: UIEvent())
            for place in way {
                finger.place = place
                if watch.state == .possible { watch.touchesMoved([finger], with: UIEvent()) }
            }
            watch.reset()
            #expect((stops > 0) == isPull, "\(way)")
            #expect(zoom.isEnabled)
        }
    }
}
