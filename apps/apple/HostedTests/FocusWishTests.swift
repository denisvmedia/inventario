import SwiftUI
import Testing
import UIKit

@testable import InventarioApp

/// Runs inside the app, because only a field in a window gets the keyboard.
@MainActor
@Suite(.serialized)
struct FocusWishTests {
    @Observable
    final class Page {
        var wish: Int? = 1
        /// The fields that are on the screen.
        var fields = [1, 2]
        /// How many times the focus goes away again, as it does while a page comes in.
        var losses = 0
        /// What the person taps.
        var tapped: Int?
        fileprivate(set) var focus: Int?
    }

    private struct Sample: View {
        @FocusState private var focus: Int?
        @Bindable var page: Page

        var body: some View {
            VStack {
                ForEach(page.fields, id: \.self) { id in
                    TextField("Field", text: .constant("")).focused($focus, equals: id)
                }
            }
            .insists(on: $page.wish, focus: $focus)
            .onChange(of: page.wish, initial: true) {
                if let wish = page.wish { focus = wish }
            }
            .onChange(of: page.tapped) { focus = page.tapped }
            .onChange(of: focus) {
                page.focus = focus
                if focus != nil, page.losses > 0 { (focus, page.losses) = (nil, page.losses - 1) }
            }
        }
    }

    private let page = Page()

    /// Shows the page, does something to it, and waits until the wish is gone.
    private func show(meanwhile act: () async throws -> Void = {}) async throws {
        let scene = try #require(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let window = UIWindow(windowScene: scene)
        window.rootViewController = UIHostingController(rootView: Sample(page: page))
        window.makeKeyAndVisible()
        defer { window.isHidden = true }
        try await act()
        while page.wish != nil { try await Task.sleep(for: .milliseconds(50)) }
    }

    @Test(.timeLimit(.minutes(1)))
    func aFieldThatComesLaterGetsTheKeyboard() async throws {
        page.fields = [2]
        try await show {
            try await Task.sleep(for: .milliseconds(300))
            page.fields = [1, 2]
        }
        #expect(page.focus == 1)
    }

    @Test(.timeLimit(.minutes(1)))
    func aFocusThatGetsLostIsSetAgain() async throws {
        page.losses = 2
        try await show()
        #expect(page.focus == 1)
        #expect(page.losses == 0)
    }

    @Test(.timeLimit(.minutes(1)))
    func theFieldThatThePersonChoosesKeepsTheKeyboard() async throws {
        try await show {
            while page.focus != 1 { try await Task.sleep(for: .milliseconds(10)) }
            page.tapped = 2
            while page.focus != 2 { try await Task.sleep(for: .milliseconds(10)) }
        }
        #expect(page.focus == 2)
    }
}
