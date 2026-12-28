import SwiftUI

/// The iPad focus system can consume bare Delete before the menu receives it. Give the
/// active selection its own responder, leaving arrows and every modified key to the system.
struct SelectionKeys: UIViewRepresentable {
    let trash: KeyboardAction?
    let end: () -> Void

    func makeUIView(context: Context) -> SelectionResponder { SelectionResponder() }

    func updateUIView(_ view: SelectionResponder, context: Context) {
        view.keys = context.environment.isEnabled ? self : nil
    }

    static func dismantleUIView(_ view: SelectionResponder, coordinator: ()) {
        view.keys = nil
        if view.isFirstResponder { view.resignFirstResponder() }
    }
}

final class SelectionResponder: UIView {
    var keys: SelectionKeys? {
        didSet {
            if (oldValue?.trash == nil) != (keys?.trash == nil), isFirstResponder {
                UIMenuSystem.main.setNeedsRebuild()
            }
        }
    }

    override var canBecomeFirstResponder: Bool {
        guard let window, window.isKeyWindow, window.rootViewController?.presentedViewController == nil
        else { return false }
        return !(window.firstResponder is any UITextInput)
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        if canBecomeFirstResponder { becomeFirstResponder() }
    }

    private var active: SelectionKeys? {
        guard isFirstResponder, window?.isKeyWindow == true, window?.rootViewController?.presentedViewController == nil
        else { return nil }
        return keys
    }

    override var keyCommands: [UIKeyCommand]? {
        guard let active else { return nil }
        let escape = UIKeyCommand(input: UIKeyCommand.inputEscape, modifierFlags: [], action: #selector(endSelection))
        guard active.trash != nil else { return [escape] }
        let delete = UIKeyCommand(input: UIKeyCommand.inputDelete, modifierFlags: [], action: #selector(askToTrash))
        delete.wantsPriorityOverSystemBehavior = true
        return [escape, delete]
    }

    @objc private func askToTrash() { active?.trash?.perform() }

    @objc private func endSelection() { active?.end() }
}
