import Foundation
import InventarioCore
import Observation

/// The lock of this app, as the screens and the window of the lock see it.
@Observable
public final class LockKeeper {
    /// What the lock screen has to say.
    enum Note: Equatable {
        case wrong, unreadable
        case changed, paused, denied
    }

    private static var ofThisApp: LockKeeper?

    let texts: LockTexts
    private(set) var lock: AppLock
    /// Whether the app has a PIN. Also true when nobody can tell now. Views and `Observations` notice each change.
    public var isOn: Bool { lock.isOn }
    /// Whether the app may show and load something. It stays true when the app locks again, so that everything is still
    /// there afterwards.
    private(set) var hasOpened = false
    /// Goes up when the person has signed out on the lock screen. Nothing that was there before is used again.
    private(set) var beginnings = 0
    /// Goes up when the lock screen has to begin anew, without the digits that somebody has typed.
    private(set) var turns = 0
    /// Goes up when the right PIN has opened the lock screen.
    private(set) var proofs = 0
    private(set) var note: Note?
    /// How many seconds the next PIN has to wait.
    private(set) var secondsToWait = 0
    /// Goes up with each wait that begins.
    private(set) var waits = 0
    /// Whether the prompt of the system is there. It makes the app inactive, and nobody has left.
    private(set) var isAsking = false
    /// What Face ID is called on this device. Nil when there is nothing like it.
    @ObservationIgnored private(set) lazy var biometricKind = biometrics.kind

    /// Told when the app has been locked or opened.
    @ObservationIgnored var hasChanged: () -> Void = {}
    @ObservationIgnored private let biometrics: any Biometrics
    @ObservationIgnored private var isOnScreen = true
    /// Whether the prompt still has to open by itself. It does so once each time the lock screen appears: the prompt
    /// makes the app inactive, and closing it must not open the next one.
    @ObservationIgnored private var asksSoon = true

    init(_ lock: AppLock, texts: LockTexts = .inventory, biometrics: any Biometrics) {
        self.lock = lock
        self.texts = texts
        self.biometrics = biometrics
        settle()
    }

    /// The one of this app. The first call comes after `Connections.ofThisApp(plane:)`, which can make the app new for
    /// a test.
    public static func ofThisApp(_ texts: LockTexts) -> LockKeeper {
        if let ofThisApp { return ofThisApp }
        #if DEBUG
        choosePinOfTest()
        #endif
        let keeper = LockKeeper(AppLock(), texts: texts, biometrics: DeviceBiometrics())
        ofThisApp = keeper
        return keeper
    }

    #if DEBUG
    /// A test starts the app with the argument `-inventario-pin` and a PIN, as if somebody had set it before.
    private static func choosePinOfTest() {
        let arguments = ProcessInfo.processInfo.arguments
        guard let name = arguments.firstIndex(of: "-inventario-pin"), name + 1 < arguments.count else { return }
        var lock = AppLock()
        try? lock.choose(arguments[name + 1])
    }
    #endif

    private func settle() {
        if !lock.isLocked { hasOpened = true }
        let seconds = Int((lock.wait / .seconds(1)).rounded(.up))
        if seconds != secondsToWait { secondsToWait = seconds }
        hasChanged()
    }

    // MARK: The app comes and goes

    /// The app has left the screen.
    func leave() {
        isOnScreen = false
        lock.leave()
        turns += 1
    }

    /// The app is about to be on the screen again. Whoever finds out first says so.
    func comeBack() {
        guard !isOnScreen else { return }
        isOnScreen = true
        lock.comeBack()
        lock.readAgain()
        asksSoon = true
        note = nil
        settle()
    }

    /// The app is in front of the person.
    func begin() {
        lock.readAgain()
        settle()
        guard lock.isLocked, asksSoon else { return }
        asksSoon = false
        if lock.usesBiometrics { Task { await ask() } }
    }

    func readAgain() {
        lock.readAgain()
        settle()
    }

    /// Counts the seconds of a wait down as long as its task runs.
    func followWait() async {
        while !Task.isCancelled, lock.wait > .zero {
            // The rest of this second.
            let rest = lock.wait
            let next = rest - .seconds(Int((rest / .seconds(1)).rounded(.up)) - 1)
            try? await Task.sleep(for: next)
            settle()
        }
    }

    /// How long the next PIN has to wait, for the person who wants to enter it.
    var waitText: LocalizedStringResource? {
        guard secondsToWait > 0 else { return nil }
        return .Lock.lockWait(String(format: "%d:%02d", secondsToWait / 60, secondsToWait % 60))
    }

    // MARK: Opening

    /// Whether the PIN is right. The lock screen opens with it, and the settings let the person change the lock.
    func check(_ pin: String) -> Bool {
        let answer = lock.check(pin)
        switch answer {
        case .right: note = nil
        case .wrong: note = .wrong
        case .tooEarly: break
        case .unreadable: note = .unreadable
        }
        let hasWaited = secondsToWait > 0
        settle()
        if !hasWaited, secondsToWait > 0 { waits += 1 }
        return answer == .right
    }

    /// Opens the lock screen with a PIN.
    func open(with pin: String) -> Bool {
        guard check(pin) else { return false }
        proofs += 1
        open()
        return true
    }

    /// The person on the lock screen is the owner.
    private func open() {
        // What happens after the app has left the screen opens nothing, because nobody would lock it again.
        guard isOnScreen else { return }
        lock.open()
        note = nil
        settle()
    }

    /// Opens the lock with Face ID or Touch ID.
    func ask() async {
        guard lock.isLocked, !isAsking else { return }
        isAsking = true
        let answer = await biometrics.ask(prompt)
        isAsking = false
        switch answer {
        case .match: open()
        case .changed, .notEnrolled:
            // Also when that cannot be stored now, the prompt refuses the new face the next time.
            try? lock.change(usesBiometrics: false)
            biometrics.turnOff()
            note = .changed
        case .paused: note = .paused
        case .denied: note = .denied
        case .noMatch, .failed: break
        }
    }

    // MARK: Changes

    func choose(_ pin: String) throws(Failure) {
        try lock.choose(pin)
        settle()
    }

    func change(minutes: Int) throws(Failure) { try lock.change(minutes: minutes) }

    /// The prompt shows that the person can use it, and it also asks for the permission of the system.
    func turnOnBiometrics() async throws(Failure) -> BiometricAnswer {
        guard !isAsking else { return .noMatch }
        isAsking = true
        defer { isAsking = false }
        let answer = await biometrics.turnOn(asking: prompt)
        if answer == .match { try lock.change(usesBiometrics: true) }
        return answer
    }

    func turnOffBiometrics() throws(Failure) {
        try lock.change(usesBiometrics: false)
        biometrics.turnOff()
    }

    /// Forgets the PIN. The lock screen stays until `beginAnew`, because the inventory can still be below it.
    func remove() throws(Failure) {
        try lock.remove()
        biometrics.turnOff()
        settle()
    }

    /// Opens the app after the person has signed out on the lock screen. That also counts when they have left the app
    /// meanwhile, because there is nothing to protect any more.
    func beginAnew() {
        beginnings += 1
        lock.open()
        note = nil
        settle()
    }

    private var prompt: BiometricTexts {
        BiometricTexts(reason: String(localized: texts.title), cancel: String(localized: .Lock.lockUsePin))
    }
}

/// The texts that name the app.
public struct LockTexts {
    let title: LocalizedStringResource
    let about: LocalizedStringResource
    let whenOff: LocalizedStringResource?

    /// `title` is in the prompt of the system, and `about` says in the settings what the lock is for.
    public init(
        title: LocalizedStringResource, about: LocalizedStringResource, whenOff: LocalizedStringResource? = nil
    ) {
        self.whenOff = whenOff
        self.title = title
        self.about = about
    }

    static let inventory = LockTexts(title: .Lock.lockTitle, about: .Lock.lockAbout)
}

extension LockKeeper.Note {
    /// `kind` is what the device has.
    func text(_ kind: BiometricKind?) -> LocalizedStringResource {
        let name = (kind ?? .face).name
        return switch self {
        case .wrong: .Lock.lockWrong
        case .unreadable: .Lock.lockUnreadable
        case .changed: .Lock.lockFingerprintsChanged(name)
        case .paused: .Lock.lockBiometricsPaused(name)
        case .denied: .Lock.lockBiometricsDenied(name)
        }
    }
}
