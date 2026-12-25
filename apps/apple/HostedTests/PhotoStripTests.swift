import SwiftUI
import Testing
import UIKit

@testable import InventarioApp
@testable import InventarioCore

/// Runs inside the app, because only a window scrolls.
@MainActor
struct PhotoStripTests {
    @Observable
    final class Place {
        var current: ItemPhoto.ID?
    }

    private struct Page: View {
        @Bindable var place: Place
        let photos: [ItemPhoto]

        var body: some View {
            PhotoStrip(photos: photos, name: "Bicycle", current: $place.current, open: nil).frame(height: 200)
        }
    }

    private let place = Place()
    private let window: UIWindow

    init() throws {
        let files = try (1...4).map {
            try InventarioCore.Attachment(
                ["id": .text("p\($0)"), "attributes": ["mime_type": "image/jpeg", "title": "Photo"]]
            )
        }
        let scene = try #require(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        window = UIWindow(windowScene: scene)
        window.frame = CGRect(x: 0, y: 0, width: 400, height: 600)
        window.rootViewController = UIHostingController(
            rootView: Page(place: place, photos: ItemPhoto.all(nil, in: files))
        )
        window.isHidden = false
    }

    private func wait(until isMet: () -> Bool) async throws {
        for _ in 0..<100 where !isMet() { try await Task.sleep(for: .milliseconds(100)) }
    }

    private func scrollView(in view: UIView) -> UIScrollView? {
        view as? UIScrollView ?? view.subviews.lazy.compactMap(scrollView).first
    }

    private func strip() async throws -> UIScrollView {
        try await wait { scrollView(in: window).map { $0.contentSize.width > 1000 } ?? false }
        return try #require(scrollView(in: window))
    }

    /// The viewer writes down the photo in sight. When it closes, the page shows this photo.
    @Test
    func theStripFollowsTheViewer() async throws {
        defer { window.isHidden = true }
        let strip = try await strip()
        #expect(strip.contentOffset.x == 0)

        place.current = "p3"

        try await wait { strip.contentOffset.x == 2 * strip.bounds.width }
        #expect(strip.contentOffset.x == 2 * strip.bounds.width)
    }

    @Test
    func anotherWidthKeepsThePhoto() async throws {
        defer { window.isHidden = true }
        let strip = try await strip()
        place.current = "p3"
        try await wait { strip.contentOffset.x == 2 * strip.bounds.width }

        window.frame.size.width = 700

        try await wait { strip.bounds.width == 700 && strip.contentOffset.x == 1400 }
        #expect(strip.contentOffset.x == 1400)
        #expect(place.current == "p3")
    }
}
