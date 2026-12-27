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

    /// The fields of one line.
    var fields: [UITextField] { inputs.compactMap { $0 as? UITextField } }
    /// All fields. One with several lines is a `UITextView`.
    var inputs: [any UIView & UITextInput] { Self.inputs(in: window) }
    /// The field that has the keyboard.
    var focused: UITextField? { fields.first(where: \.isFirstResponder) }

    func close() {
        window.isHidden = true
    }

    private static func inputs(in view: UIView) -> [any UIView & UITextInput] {
        (view as? any UIView & UITextInput).map { [$0] } ?? view.subviews.flatMap(inputs)
    }
}

extension UIView {
    /// What is in a field, whatever its kind.
    var entered: String { (self as? UITextField)?.text ?? (self as? UITextView)?.text ?? "" }
}

/// Looks again and again. The time limit of the test ends it.
@MainActor
func wait(until isMet: () -> Bool) async throws {
    while !isMet() { try await Task.sleep(for: .milliseconds(10)) }
}
