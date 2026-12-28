import InventarioCore
import SwiftUI

/// What the lock needs from the app when the person has forgotten the PIN.
struct LockExit {
    /// Ends the session on this device and on the server.
    let signOut: () async throws -> Void
    /// How many files are not on the server yet.
    let countUnsent: () async -> Int
}

/// Asks for the PIN, and lets the owner in with Face ID or Touch ID.
struct LockScreen: View {
    @State private var leaving = Submission()
    /// What the person loses with the sign-out, while the question about it is there.
    @State private var question: String?
    let keeper: LockKeeper
    let exit: LockExit

    var body: some View {
        content
            .disabled(leaving.isBusy)
            .overlay {
                if leaving.isBusy {
                    ProgressLine()
                        .frame(maxHeight: .infinity)
                        .background { Color.brandBackground.opacity(0.8).ignoresSafeArea() }
                }
            }
            .task(id: keeper.waits) { await keeper.followWait() }
            .onChange(of: keeper.note) {
                // The pad reads out a wrong PIN.
                if let note = keeper.note, note != .wrong { note.text(keeper.biometricKind).announce() }
            }
            .alert(
                Text(.Lock.lockForgotAction),
                isPresented: Binding { question != nil } set: { if !$0 { question = nil } }, presenting: question
            ) { _ in
                Button(.Lock.lockForgotAction, role: .destructive, action: signOut)
                    .accessibilityIdentifier("confirm-forgot")
                Button(.Common.cancel, role: .cancel) {}
            } message: {
                Text(verbatim: $0)
            }
            .alert(
                Text(leaving.failure?.text ?? .Common.errorUnexpected),
                isPresented: Binding { leaving.failure != nil } set: { if !$0 { leaving.reset() } }
            ) {
                Button(.Common.close, role: .cancel) {}
            }
    }

    @ViewBuilder private var content: some View {
        if keeper.lock.isReadable {
            LockPad(keeper: keeper) { forgot }.id(keeper.lock.digits)
        } else {
            ScrollView {
                VStack(spacing: 20) {
                    LockSymbol()
                    Text(.Lock.lockUnreadable).multilineTextAlignment(.center).accessibilityIdentifier("pin-message")
                    MainButton(.Common.retry, isBusy: false, action: keeper.readAgain)
                    forgot
                }
                .padding(24)
                .frame(maxWidth: 420)
                .frame(maxWidth: .infinity)
            }
            .defaultScrollAnchor(.center, for: .alignment)
            .scrollBounceBehavior(.basedOnSize)
        }
    }

    private var forgot: some View {
        Button {
            Task { question = Self.question(unsent: await exit.countUnsent()) }
        } label: {
            Text(.Lock.lockForgot)
                .multilineTextAlignment(.center)
                .frame(minHeight: 44)
                .contentShape(.rect)
        }
        .accessibilityIdentifier("forgot-pin")
    }

    private static func question(unsent: Int) -> String {
        let question = String(localized: .Lock.lockForgotText)
        return unsent == 0 ? question : question + "\n\n" + String(localized: .Shell.unsentFilesDeleted(unsent))
    }

    private func signOut() {
        leaving.run {
            try await exit.signOut()
            // The PIN has gone together with the session. If the device has kept it, the next try removes it.
            if keeper.isOn { try keeper.remove() }
        } onSuccess: {
            keeper.beginAnew()
        }
    }
}

private struct LockPad<Footer: View>: View {
    @State private var entry: PinEntry
    private let keeper: LockKeeper
    private let footer: Footer

    init(keeper: LockKeeper, @ViewBuilder footer: () -> Footer) {
        self.keeper = keeper
        self.footer = footer()
        _entry = State(initialValue: PinEntry(length: keeper.lock.digits, enter: keeper.open(with:)))
    }

    var body: some View {
        PinPad(
            title: .Lock.lockEnter, message: keeper.waitText ?? keeper.note?.text(keeper.biometricKind), entry: entry,
            canType: keeper.secondsToWait == 0, hasSymbol: true, shortcut: shortcut
        ) {
            footer
        }
        .onChange(of: keeper.turns) { entry.clear() }
    }

    private var shortcut: PinShortcut? {
        guard keeper.lock.usesBiometrics, let kind = keeper.biometricKind else { return nil }
        return PinShortcut(kind: kind) { Task { await keeper.ask() } }
    }
}
