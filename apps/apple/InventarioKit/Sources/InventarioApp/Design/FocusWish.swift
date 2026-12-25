import SwiftUI

extension View {
    /// Makes sure that the field in `wish` gets the keyboard. The one who sets the wish also sets the focus. The wish
    /// becomes nil when the field has the keyboard, or when the person has chosen another field.
    ///
    /// SwiftUI can drop a focus that is set while a page takes the place of another one, and it does not tell. So this
    /// looks at the window, and sets the focus again.
    func insists<ID: Hashable>(on wish: Binding<ID?>, focus: FocusState<ID?>.Binding) -> some View {
        modifier(FocusWish(wish: wish, focus: focus))
    }
}

private struct FocusWish<ID: Hashable>: ViewModifier {
    @Binding var wish: ID?
    let focus: FocusState<ID?>.Binding

    func body(content: Content) -> some View {
        content.task(id: wish) {
            if let wish { await insist(on: wish) }
        }
    }

    private func insist(on field: ID) async {
        var successes = 0
        // Some seconds. A field that never comes does not keep the app busy.
        for look in 1...50 {
            guard (try? await Task.sleep(for: .milliseconds(100))) != nil else { return }
            switch focus.wrappedValue {
            case field where UIApplication.shared.isEditing:
                // The page that goes can still take the keyboard away.
                successes += 1
                if successes == 2 { return wish = nil }
            case field:
                // The same value again would change nothing.
                if look.isMultiple(of: 5) { focus.wrappedValue = nil }
            case nil: focus.wrappedValue = field
            default: return wish = nil
            }
        }
        wish = nil
    }
}

extension UIApplication {
    /// Whether a text field has the keyboard.
    fileprivate var isEditing: Bool {
        connectedScenes.compactMap { $0 as? UIWindowScene }.flatMap(\.windows)
            .contains { $0.firstResponder is any UITextInput }
    }
}

extension UIView {
    /// The view that has the keyboard, if it is this one or inside of it.
    fileprivate var firstResponder: UIView? {
        isFirstResponder ? self : subviews.lazy.compactMap(\.firstResponder).first
    }
}
