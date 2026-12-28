import InventarioCore
import SwiftUI

/// Turns the lock on and off. Both apps have it.
///
/// An open app is not enough to get here: whoever holds the device needs the present PIN, also after they have left the
/// app from here. The PIN on the lock screen in front of this page counts.
public struct AppLockPage: View {
    private enum Step: Equatable {
        case prove, settings, choose
        /// `pin` is the one to type once more.
        case again(pin: String)
    }

    @Environment(\.scenePhase) private var scenePhase
    @Environment(LockKeeper.self) private var keeper
    @Environment(Banners.self) private var banners: Banners?
    @State private var step: Step?
    @State private var isInSight = false
    /// Why a new PIN was not taken.
    @State private var problem: LocalizedStringResource?

    public init() {}

    public var body: some View {
        page
            .navigationTitle(Text(.Settings.appLock))
            .navigationBarTitleDisplayMode(.inline)
            .navigationBarBackButtonHidden(isChoosing)
            .toolbar {
                if isChoosing {
                    ToolbarItem(placement: .cancellationAction) {
                        Button(.Common.cancel) { go(to: .settings) }.accessibilityIdentifier("cancel")
                    }
                }
            }
            .onChange(of: scenePhase) {
                if scenePhase == .background, keeper.isOn { go(to: .prove) }
            }
            .onAppear { isInSight = true }
            .onDisappear { isInSight = false }
            .onChange(of: keeper.proofs) { if isInSight { go(to: .settings) } }
    }

    @ViewBuilder private var page: some View {
        switch step ?? (keeper.isOn ? .prove : .settings) {
        case .prove:
            LockProof(keeper: keeper) { go(to: .settings) }
        case .settings:
            LockSettings(keeper: keeper) { go(to: .choose) } tell: { banners?.show($0) }
        case .choose:
            NewPin(
                title: .Lock.lockNew, hint: .Lock.lockNewHint, problem: problem, length: nil, enter: take
            )
            .id("choose")
        case .again(let pin):
            NewPin(title: .Lock.lockRepeat, hint: nil, problem: problem, length: pin.count) { confirm($0, pin) }
                .id("again")
        }
    }

    private var isChoosing: Bool {
        switch step {
        case .choose, .again: true
        default: false
        }
    }

    private func go(to next: Step, because problem: LocalizedStringResource? = nil) {
        self.problem = problem
        step = next
    }

    private func take(_ pin: String) -> Bool {
        guard !LockRules.isEasy(pin) else {
            problem = .Lock.lockEasy
            return false
        }
        go(to: .again(pin: pin))
        return true
    }

    private func confirm(_ pin: String, _ chosen: String) -> Bool {
        guard pin == chosen else {
            go(to: .choose, because: .Lock.lockDiffers)
            LocalizedStringResource.Lock.lockDiffers.announce()
            return false
        }
        do {
            try keeper.choose(pin)
        } catch {
            go(to: .choose, because: error.text)
            return false
        }
        go(to: .settings)
        banners?.show(.Lock.lockIsOn)
        return true
    }
}

/// Asks for the present PIN. A wrong one counts as on the lock screen.
private struct LockProof: View {
    @State private var entry: PinEntry
    private let keeper: LockKeeper

    init(keeper: LockKeeper, passed: @escaping () -> Void) {
        self.keeper = keeper
        _entry = State(initialValue: PinEntry(length: keeper.lock.digits) { [keeper] pin in
            guard keeper.check(pin) else { return false }
            passed()
            return true
        })
    }

    var body: some View {
        PinPad(
            title: .Lock.lockEnter, message: keeper.waitText ?? keeper.note?.text(keeper.biometricKind), entry: entry,
            canType: keeper.secondsToWait == 0
        ) {}
        .pageBackground()
        .task(id: keeper.waits) { await keeper.followWait() }
    }
}

/// Lets the person type a PIN that is not in use yet.
private struct NewPin: View {
    @State private var entry: PinEntry
    private let title: LocalizedStringResource
    private let hint: LocalizedStringResource?
    private let problem: LocalizedStringResource?

    init(
        title: LocalizedStringResource, hint: LocalizedStringResource?, problem: LocalizedStringResource?, length: Int?,
        enter: @escaping (String) -> Bool
    ) {
        self.title = title
        self.hint = hint
        self.problem = problem
        _entry = State(initialValue: PinEntry(length: length, enter: enter))
    }

    var body: some View {
        PinPad(title: title, hint: hint, message: problem, entry: entry, canType: true) {
            if entry.length == nil {
                MainButton(.Lock.lockContinue, isBusy: false, action: entry.submit)
                    .disabled(!entry.canSubmit)
                    .frame(maxWidth: 320)
            }
        }
        .pageBackground()
    }
}
