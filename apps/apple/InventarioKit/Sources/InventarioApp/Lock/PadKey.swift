import SwiftUI

/// A key of the number pad. It acts when the finger comes down and not when it leaves, as a keyboard does, and two
/// thumbs can type at once.
struct PadKey<Face: View>: View {
    @State private var isDown = false
    @Environment(\.isEnabled) private var isEnabled
    private let name: Text
    private let id: String
    private let size: CGFloat
    private let hasPlate: Bool
    private let press: () -> Void
    private let face: Face

    /// `name` is for VoiceOver. Without a plate, only the finger shows the place of the key.
    init(
        _ name: Text, id: String, size: CGFloat, hasPlate: Bool = true, press: @escaping () -> Void,
        @ViewBuilder face: () -> Face
    ) {
        self.name = name
        self.id = id
        self.size = size
        self.hasPlate = hasPlate
        self.press = press
        self.face = face()
    }

    var body: some View {
        face
            .accessibilityHidden(true)
            .frame(width: size, height: size)
            .background {
                Circle().fill(.brandSurface).opacity(hasPlate ? 1 : 0)
                Circle().fill(.tint).opacity(isDown ? 0.35 : 0)
            }
            .opacity(isEnabled ? 1 : 0.4)
            // The answer to a finger is there at once, and it fades.
            .animation(isDown ? nil : .easeOut(duration: 0.3), value: isDown)
            .overlay { TouchArea(isDown: $isDown, id: id, press: press).accessibilityLabel(name) }
            .contentShape(.hoverEffect, .circle)
            .hoverEffect(.highlight, isEnabled: isEnabled)
    }
}

private struct TouchArea: UIViewRepresentable {
    @Binding var isDown: Bool
    let id: String
    let press: () -> Void

    func makeUIView(context: Context) -> TouchControl { TouchControl() }

    func updateUIView(_ control: TouchControl, context: Context) {
        control.isEnabled = context.environment.isEnabled
        control.accessibilityIdentifier = id
        control.press = press
        control.shows = { isDown = $0 }
    }
}

/// `UIControl` follows a finger of its own for each key.
final class TouchControl: UIControl {
    var press: () -> Void = {}
    var shows: (Bool) -> Void = { _ in }

    init() {
        super.init(frame: .zero)
        isAccessibilityElement = true
        accessibilityTraits = .button
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    override func beginTracking(_ touch: UITouch, with event: UIEvent?) -> Bool {
        shows(true)
        press()
        return true
    }

    override func endTracking(_ touch: UITouch?, with event: UIEvent?) { shows(false) }

    override func cancelTracking(with event: UIEvent?) { shows(false) }

    /// VoiceOver and the other helpers of the system have no finger.
    override func accessibilityActivate() -> Bool {
        guard isEnabled else { return false }
        press()
        return true
    }
}
