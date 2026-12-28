import SwiftUI

/// Lets a keyboard on a cable or in a case type the PIN. The view is empty, and it has the focus of its window as long
/// as it is there.
struct HardwareKeys: UIViewRepresentable {
    let entry: PinEntry
    let isEnabled: Bool

    func makeUIView(context: Context) -> KeyView { KeyView() }

    func updateUIView(_ view: KeyView, context: Context) {
        view.entry = isEnabled && context.environment.isEnabled ? entry : nil
    }
}

final class KeyView: UIView {
    var entry: PinEntry?

    override var canBecomeFirstResponder: Bool { true }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        if window != nil { becomeFirstResponder() }
    }

    override func pressesBegan(_ presses: Set<UIPress>, with event: UIPressesEvent?) {
        let others = presses.filter { !take($0) }
        if !others.isEmpty { super.pressesBegan(others, with: event) }
    }

    /// Whether the key is a digit.
    private func take(_ press: UIPress) -> Bool {
        guard let key = press.key, key.modifierFlags.isDisjoint(with: [.command, .control, .alternate]),
            let digit = key.characters.first, digit.isASCII, digit.isNumber
        else { return false }
        entry?.type(digit)
        return true
    }

    /// The system keeps these keys for itself, unless there is a command for them.
    override var keyCommands: [UIKeyCommand]? {
        [
            UIKeyCommand(input: "\u{8}", modifierFlags: [], action: #selector(erase)),
            UIKeyCommand(input: "\r", modifierFlags: [], action: #selector(submit))
        ]
    }

    @objc private func erase() { entry?.erase() }

    @objc private func submit() { if entry?.canSubmit == true { entry?.submit() } }
}
