import SwiftUI
import Testing
import UIKit

@testable import InventarioApp

/// Runs inside the app, because a view gets its frame only in a window.
@MainActor
struct ErrorRowTests {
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
