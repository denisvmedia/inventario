import SwiftUI
import Testing
import UIKit

@testable import InventarioApp
@testable import InventarioCore

/// Runs inside the app, because only a window has a navigation bar and a keyboard.
@MainActor
@Suite(.timeLimit(.minutes(1)))
struct SecondStepTests {
    private let window: UIWindow

    init() throws {
        let scene = try #require(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        window = UIWindow(windowScene: scene)
    }

    @Test
    func theCodeIsTheFirstPageAfterASessionThatNeedsIt() async throws {
        let store = MemorySessionStore(
            SavedConnection(endpoint: try Endpoint("home.example"), scope: "scope", session: nil)
        )
        let connections = Connections(plane: .inventory, client: AppClient(device: .iPhone), store: store)
        try await connections.restore()
        var active = try #require(await connections.active)
        active.secondStep = Secret("token")
        // A window of its own has the phase of an app in the background.
        let screen = SignInScreen(active, offersAccounts: false, texts: .inventory) { _, _ in EmptyView?.none }
            .environment(\.scenePhase, .active)
        window.rootViewController = UIHostingController(rootView: screen)
        window.makeKeyAndVisible()
        defer { window.isHidden = true }

        try await wait { typedText == .oneTimeCode }
        // SwiftUI can build a page hundreds of times when it is pushed while the stack appears.
        #expect(stack?.viewControllers.count == 1)

        let cancel = try #require(stack?.navigationBar.topItem?.leadingItemGroups.first?.barButtonItems.first)
        try #require(UIApplication.shared.sendAction(
            try #require(cancel.action), to: cancel.target, from: cancel, for: nil
        ))
        try await wait { typedText == .username }
        #expect(stack?.viewControllers.count == 1)
    }

    /// What the field with the keyboard asks for.
    private var typedText: UITextContentType? {
        func find(_ view: UIView) -> UIView? {
            view.isFirstResponder ? view : view.subviews.lazy.compactMap(find).first
        }
        return (find(window) as? UITextField)?.textContentType
    }

    private var stack: UINavigationController? {
        func find(_ controller: UIViewController) -> UINavigationController? {
            controller as? UINavigationController ?? controller.children.lazy.compactMap(find).first
        }
        return window.rootViewController.flatMap(find)
    }

    private func wait(until condition: () -> Bool) async throws {
        while !condition() { try await Task.sleep(for: .milliseconds(20)) }
    }
}
