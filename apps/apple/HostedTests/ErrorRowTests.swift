import SwiftUI
import Testing
import UIKit

@testable import InventarioApp

/// Runs inside the app, because a view gets its frame only in a window.
@MainActor
struct ErrorRowTests {
    @Test
    func theFadeAboveTheButtonAlsoCoversAnError() {
        let place = ErrorPlace()
        place.text = "Invalid address"
        // A 59-point row in landscape can overlap the button by 13 points
        // while the text itself still ends a few points above the button.
        place.buttonTop = 172
        place.frames["Invalid address"] = CGRect(x: 78, y: 126, width: 718, height: 43)
        #expect(place.isCovered)
        place.buttonTop = 185
        #expect(!place.isCovered)
        place.buttonTop = 184
        #expect(place.isCovered)
        place.text = nil
        #expect(!place.isCovered)
    }

    @Test
    func theFormFollowsTheErrorTogetherWithItsRemedy() async throws {
        let place = ErrorPlace()
        place.text = "Something is wrong"
        let row = ErrorRow("Something is wrong") { Color.clear.frame(height: 150) }
        let scene = try #require(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let window = UIWindow(windowScene: scene)
        window.rootViewController = UIHostingController(rootView: row.environment(\.errorPlace, place))
        window.isHidden = false
        defer { window.isHidden = true }

        for _ in 0..<50 where place.height == 0 { try await Task.sleep(for: .milliseconds(100)) }

        #expect(place.height > 150)
    }
}
