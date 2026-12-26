import SwiftUI
import Testing
import UIKit

/// Shows a view in a window of its own. The test closes it.
@MainActor
struct HostedWindow {
    let window: UIWindow

    init(_ view: some View) throws {
        let scene = try #require(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        window = UIWindow(windowScene: scene)
        window.rootViewController = UIHostingController(rootView: view)
        window.makeKeyAndVisible()
    }

    var fields: [UITextField] { Self.fields(in: window) }
    /// The field that has the keyboard.
    var focused: UITextField? { fields.first(where: \.isFirstResponder) }

    func close() {
        window.isHidden = true
    }

    private static func fields(in view: UIView) -> [UITextField] {
        (view as? UITextField).map { [$0] } ?? view.subviews.flatMap(fields)
    }
}
