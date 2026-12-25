import SwiftUI

extension View {
    /// Makes sure that the field in `wish` gets the keyboard. The one who sets the wish also sets the focus. The wish
    /// becomes nil when the field has kept the keyboard for a moment, when the person has chosen another field, and in
    /// any case after five seconds.
    ///
    /// SwiftUI can drop a focus that is set while a page takes the place of another one, and it does not tell. So this
    /// looks at the window, and sets the focus again. It knows a field by its `focusMark`.
    func insists<ID: Hashable>(on wish: Binding<ID?>, focus: FocusState<ID?>.Binding) -> some View {
        modifier(FocusWish(wish: wish, focus: focus))
    }

    /// Lets `insists(on:focus:)` find this text field. `FieldRow` and `PasswordRow` have a mark.
    func focusMark<ID: Hashable>(_ id: ID) -> some View {
        background { FocusMark(id: id).accessibilityHidden(true) }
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
        /// How many looks in a row have found the keyboard at the field.
        var successes = 0
        // A field that never comes does not keep the app busy.
        for look in 1...50 {
            guard (try? await Task.sleep(for: .milliseconds(100))) != nil else { return }
            let isThere = focus.wrappedValue == field && UIApplication.shared.hasKeyboard(field)
            successes = isThere ? successes + 1 : 0
            switch focus.wrappedValue {
            case field where isThere:
                // The page that goes can still take the keyboard away.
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

/// An empty view in the place of a text field. SwiftUI does not tell which field a view of UIKit belongs to.
private struct FocusMark: UIViewRepresentable {
    final class Mark: UIView {
        var id: AnyHashable?
    }

    let id: AnyHashable

    func makeUIView(context: Context) -> Mark {
        let mark = Mark()
        mark.isUserInteractionEnabled = false
        return mark
    }

    func updateUIView(_ mark: Mark, context: Context) { mark.id = id }
}

extension UIApplication {
    /// Whether the field with this mark has the keyboard.
    func hasKeyboard(_ id: AnyHashable) -> Bool {
        connectedScenes.compactMap { $0 as? UIWindowScene }.flatMap(\.windows)
            .contains { $0.firstResponder?.markedID == id }
    }
}

extension UIView {
    /// The view that has the keyboard, if it is this one or inside of it.
    fileprivate var firstResponder: UIView? {
        isFirstResponder ? self : subviews.lazy.compactMap(\.firstResponder).first
    }

    /// The id of the mark behind this text field. Only the nearest marks count, because a page that goes can have a
    /// field in the same place as the one that comes.
    fileprivate var markedID: AnyHashable? {
        let center = CGPoint(x: bounds.midX, y: bounds.midY)
        return sequence(first: self, next: \.superview).lazy.map(\.marks).first { !$0.isEmpty }?
            .first { $0.bounds.contains(convert(center, to: $0)) }?.id
    }

    private var marks: [FocusMark.Mark] {
        (self as? FocusMark.Mark).map { [$0] } ?? subviews.flatMap(\.marks)
    }
}
