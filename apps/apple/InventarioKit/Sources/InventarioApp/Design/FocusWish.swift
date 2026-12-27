import SwiftUI

extension View {
    /// Makes sure that the field in `wish` gets the keyboard. The one who sets the wish also sets the focus. The wish
    /// becomes nil when the field has kept the keyboard for a moment, when the person has chosen another field, and in
    /// any case after five seconds.
    ///
    /// SwiftUI can drop a focus that is set while a page takes the place of another one, and it does not tell. So this
    /// looks at the window, and gives the keyboard to the field itself. The focus follows, as it does after a tap. It
    /// knows the fields inside of this view by their `focusMark`, and `page` tells them from those of a page that goes.
    func insists<ID: Hashable>(on wish: Binding<ID?>, in page: Namespace.ID) -> some View {
        modifier(FocusWish(wish: wish, page: page))
    }

    /// Lets `insists(on:in:)` find this text field. Every row with a field has a mark.
    func focusMark<ID: Hashable>(_ id: ID) -> some View {
        background { FocusMark(id: id).accessibilityHidden(true) }
    }
}

private struct FocusWish<ID: Hashable>: ViewModifier {
    @Binding var wish: ID?
    let page: Namespace.ID

    func body(content: Content) -> some View {
        content
            .environment(\.focusPage, page)
            .task(id: wish) {
                if let wish { await insist(on: wish) }
            }
    }

    private func insist(on field: ID) async {
        var course = FocusCourse(to: field, from: holder)
        // The next wish can be there some time before SwiftUI ends the task of this one.
        while (try? await Task.sleep(for: .milliseconds(100))) != nil, wish == field {
            switch course.next(holder: holder) {
            case .wait: break
            // A focus in SwiftUI changes only some time later, and could take the keyboard from a field that the person
            // has tapped meanwhile.
            case .take:
                let id = AnyHashable(field)
                UIApplication.shared.textField { $0.page == page && $0.id == id }?.becomeFirstResponder()
            case .end: return wish = nil
            }
        }
    }

    /// The field of this page that has the keyboard.
    private var holder: ID? {
        UIApplication.shared.keyboardMarks.first { $0.page == page }?.id as? ID
    }
}

/// What to do after each look at the window, until a field has the keyboard.
struct FocusCourse<ID: Equatable> {
    enum Step { case wait, take, end }

    private let field: ID
    /// The field that the focus is about to leave.
    private var old: ID?
    private var looks = 0
    /// How many looks in a row have found the keyboard at the field.
    private var successes = 0

    init(to field: ID, from old: ID?) {
        self.field = field
        self.old = old
    }

    /// `holder` is the field of the page that has the keyboard.
    mutating func next(holder: ID?) -> Step {
        looks += 1
        successes = holder == field ? successes + 1 : 0
        // The page that goes can still take the keyboard away. A field that never comes does not keep the app busy.
        if successes == 2 || looks == 50 { return .end }
        // SwiftUI drops a focus for a field that the list has to scroll to first, and the old one keeps the keyboard.
        if let holder, holder == old { return looks > 5 ? .take : .wait }
        // The field before has lost the keyboard. If it gets it once more, the person has gone back to it.
        old = nil
        guard let holder else { return .take }
        // Any other field is the choice of the person.
        return holder == field ? .wait : .end
    }
}

extension EnvironmentValues {
    /// The page that a field belongs to.
    @Entry fileprivate var focusPage: Namespace.ID?
}

/// An empty view in the place of a text field. SwiftUI does not tell which field a view of UIKit belongs to.
private struct FocusMark: UIViewRepresentable {
    let id: AnyHashable

    func makeUIView(context: Context) -> FocusMarkView {
        let mark = FocusMarkView()
        mark.isUserInteractionEnabled = false
        return mark
    }

    func updateUIView(_ mark: FocusMarkView, context: Context) {
        (mark.id, mark.page) = (id, context.environment.focusPage)
    }
}

final class FocusMarkView: UIView {
    fileprivate(set) var id: AnyHashable?
    /// The one that `insists(on:in:)` got.
    fileprivate(set) var page: Namespace.ID?
}

extension UIApplication {
    /// The marks of the fields that have the keyboard, one for each window at most.
    var keyboardMarks: [FocusMarkView] {
        windows.compactMap(\.firstResponder?.mark)
    }

    /// The text field in front of the first mark that `isWanted`.
    fileprivate func textField(where isWanted: (FocusMarkView) -> Bool) -> UIView? {
        windows.lazy.flatMap(\.textFields).first { $0.mark.map(isWanted) ?? false }
    }

    private var windows: [UIWindow] { connectedScenes.compactMap { $0 as? UIWindowScene }.flatMap(\.windows) }
}

extension UIView {
    /// The view that has the keyboard, if it is this one or inside of it. A lazy sequence would look into each view
    /// twice, and so twice as often with each level: a form in a sheet has so many that one look took seconds.
    fileprivate var firstResponder: UIView? {
        if isFirstResponder { return self }
        for view in subviews {
            if let found = view.firstResponder { return found }
        }
        return nil
    }

    fileprivate var textFields: [UIView] {
        self is any UITextInput ? [self] : subviews.flatMap(\.textFields)
    }

    /// The mark behind this text field. Only the nearest marks count, because a page that goes can have a field in the
    /// same place as the one that comes.
    fileprivate var mark: FocusMarkView? {
        let center = CGPoint(x: bounds.midX, y: bounds.midY)
        return sequence(first: self, next: \.superview).lazy.map(\.marks).first { !$0.isEmpty }?
            .first { $0.bounds.contains(convert(center, to: $0)) }
    }

    private var marks: [FocusMarkView] {
        (self as? FocusMarkView).map { [$0] } ?? subviews.flatMap(\.marks)
    }
}
