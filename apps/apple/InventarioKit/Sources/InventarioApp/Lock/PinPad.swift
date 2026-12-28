import InventarioCore
import SwiftUI

/// The key for Face ID or Touch ID.
struct PinShortcut {
    let kind: BiometricKind
    let ask: () -> Void
}

/// Dots for the digits of a PIN and a number pad.
struct PinPad<Footer: View>: View {
    @Environment(\.dynamicTypeSize) private var typeSize
    let title: LocalizedStringResource
    var hint: LocalizedStringResource?
    /// What is wrong.
    let message: LocalizedStringResource?
    let entry: PinEntry
    /// Whether the next PIN is accepted now.
    let canType: Bool
    var hasSymbol = false
    var shortcut: PinShortcut?
    @ViewBuilder let footer: Footer

    var body: some View {
        GeometryReader { room in
            // On a low screen the keys are beside the title.
            if room.size.height < 560, room.size.width > room.size.height {
                HStack(spacing: 24) {
                    VStack(spacing: 8) {
                        head
                        footer
                    }
                    .frame(maxWidth: .infinity)
                    keys(size: ((room.size.height - 3 * Self.rowSpace) / 4).clamped(to: 44...72))
                        .frame(maxWidth: .infinity)
                }
                .padding(.horizontal, 24)
            } else {
                VStack(spacing: 20) {
                    head
                    // Large text needs more of the room.
                    let share = typeSize.isAccessibilitySize ? 0.5 : 0.56
                    keys(size: ((room.size.height * share - 3 * Self.rowSpace) / 4).clamped(to: 44...76))
                    footer
                }
                .padding(.horizontal, 24)
                .padding(.bottom, 12)
                .frame(maxHeight: 740)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .background { HardwareKeys(entry: entry, isEnabled: canType).accessibilityHidden(true) }
        .sensoryFeedback(.impact(weight: .light), trigger: entry.presses)
        .sensoryFeedback(.error, trigger: entry.refusals)
        .onChange(of: entry.digits.count) { _, count in
            if count > 0 { LocalizedStringResource.Lock.lockTyped(count).announce() }
        }
        .onChange(of: entry.refusals) { message?.announce() }
    }

    private static var rowSpace: CGFloat { 14 }

    // MARK: Parts

    /// It takes the room that the keys leave, and scrolls when the text is larger.
    private var head: some View {
        ScrollView {
            VStack(spacing: 14) {
                if hasSymbol, !typeSize.isAccessibilitySize { LockSymbol() }
                Text(title)
                    .font(.title2.bold())
                    .accessibilityAddTraits(.isHeader)
                    .accessibilityIdentifier("pin-title")
                if let hint { Text(hint).foregroundStyle(.brandMuted) }
                PinDots(entry: entry)
                Text(message ?? "")
                    .font(.callout)
                    .foregroundStyle(.brandDanger)
                    // The room for two lines is always there, so that nothing moves when a message comes.
                    .frame(minHeight: 44, alignment: .top)
                    .accessibilityHidden(message == nil)
                    .accessibilityIdentifier("pin-message")
            }
            .multilineTextAlignment(.center)
            .frame(maxWidth: 420)
            .frame(maxWidth: .infinity)
            .padding(.top, 12)
        }
        .defaultScrollAnchor(.center, for: .alignment)
        .scrollBounceBehavior(.basedOnSize)
        .scrollIndicators(.hidden)
    }

    private func keys(size: CGFloat) -> some View {
        Grid(horizontalSpacing: size * 0.32, verticalSpacing: Self.rowSpace) {
            ForEach(["123", "456", "789"], id: \.self) { row in
                GridRow { ForEach(Array(row), id: \.self) { digit($0, size: size) } }
            }
            GridRow {
                if let shortcut {
                    PadKey(
                        Text(.Lock.lockFingerprint(shortcut.kind.name)), id: "biometrics", size: size, hasPlate: false,
                        press: shortcut.ask
                    ) {
                        Image(systemName: shortcut.kind.symbol).font(.system(size: size * 0.42)).foregroundStyle(.tint)
                    }
                } else {
                    Color.clear.frame(width: size, height: size)
                }
                digit("0", size: size)
                PadKey(Text(.Lock.lockErase), id: "erase", size: size, hasPlate: false, press: entry.erase) {
                    Image(systemName: "delete.backward").font(.system(size: size * 0.32))
                }
                .opacity(entry.digits.isEmpty ? 0 : 1)
                .disabled(entry.digits.isEmpty)
            }
        }
        // The digits have the same places in every language.
        .environment(\.layoutDirection, .leftToRight)
    }

    private func digit(_ digit: Character, size: CGFloat) -> some View {
        PadKey(Text(verbatim: String(digit)), id: "digit-\(digit)", size: size) {
            entry.type(digit)
        } face: {
            // The keypad stays within the window, even with the largest text in landscape.
            Text(verbatim: String(digit))
                .font(.largeTitle.monospacedDigit())
                .fontDesign(.rounded)
                .lineLimit(1)
                .minimumScaleFactor(0.25)
                .frame(width: size * 0.8, height: size * 0.8)
        }
        .disabled(!canType)
    }
}

/// A place for each digit, which shows whether there is one. They shake when the PIN was refused.
private struct PinDots: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let entry: PinEntry

    var body: some View {
        HStack(spacing: 16) {
            ForEach(0..<entry.places, id: \.self) { place in
                let isFilled = place < entry.filled
                // The last places of a new PIN can stay empty.
                let isNeeded = entry.length != nil || place < max(entry.digits.count, LockRules.length.lowerBound)
                Circle()
                    .strokeBorder(entry.isRefused ? .brandDanger : .brandMuted, lineWidth: isFilled ? 0 : 1.5)
                    .background { if isFilled { Circle().fill(entry.isRefused ? .brandDanger : .accentColor) } }
                    .frame(width: isNeeded ? 14 : 8, height: isNeeded ? 14 : 8)
            }
        }
        .frame(height: 44)
        .contentShape(.accessibility, .rect)
        .keyframeAnimator(initialValue: CGFloat.zero, trigger: entry.refusals) { [reduceMotion] dots, shift in
            dots.offset(x: reduceMotion ? 0 : shift)
        } keyframes: { _ in
            for shift in [18, -14, 9, -5, 0] as [CGFloat] { LinearKeyframe(shift, duration: 0.06) }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(.Lock.lockTyped(entry.digits.count)))
        .accessibilityIdentifier("pin-dots")
    }
}

/// Stands for the lock where nothing of the inventory may be seen.
struct LockSymbol: View {
    var body: some View {
        Image(systemName: "lock.fill")
            .font(.system(size: 26, weight: .semibold))
            .foregroundStyle(.brandOnAccent)
            .frame(width: 60, height: 60)
            .background(.tint, in: .rect(cornerRadius: 16))
            .accessibilityHidden(true)
    }
}

extension BiometricKind {
    var symbol: String { self == .face ? "faceid" : "touchid" }
}

extension Comparable {
    fileprivate func clamped(to limits: ClosedRange<Self>) -> Self {
        min(max(self, limits.lowerBound), limits.upperBound)
    }
}
