import SwiftUI
import Testing
import UIKit

@testable import InventarioApp

/// The theme in a window, because the system applies it there.
@MainActor
@Suite(.serialized)
struct ThemeTests {
    @Observable
    final class Seen {
        var scheme: ColorScheme?
    }

    struct Page: View {
        @Environment(\.colorScheme) private var scheme
        let seen: Seen

        var body: some View {
            Color.clear.onChange(of: scheme, initial: true) { seen.scheme = scheme }
        }
    }

    private func wait(_ isMet: () -> Bool) async throws {
        for _ in 0..<100 where !isMet() { try await Task.sleep(for: .milliseconds(100)) }
    }

    @Test
    func theThemeChangesAtOnceAndGoesBackToTheDevice() async throws {
        let old = UserDefaults.standard.string(forKey: AppTheme.key)
        defer { UserDefaults.standard.set(old, forKey: AppTheme.key) }
        UserDefaults.standard.set(AppTheme.dark.rawValue, forKey: AppTheme.key)
        let scene = try #require(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let window = UIWindow(windowScene: scene)
        defer { window.isHidden = true }
        // The device is light.
        window.overrideUserInterfaceStyle = .light
        let seen = Seen()
        window.rootViewController = UIHostingController(rootView: Page(seen: seen).chosenTheme())
        window.isHidden = false

        try await wait { seen.scheme == .dark }
        #expect(seen.scheme == .dark)

        UserDefaults.standard.set(AppTheme.system.rawValue, forKey: AppTheme.key)
        try await wait { seen.scheme == .light }
        #expect(seen.scheme == .light)
    }
}
