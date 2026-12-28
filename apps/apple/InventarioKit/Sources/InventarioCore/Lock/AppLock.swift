import CryptoKit
import Foundation

/// Keeps the app closed behind a PIN of its own. The passcode of the device does not open it, because the people around
/// the owner often know that one.
public struct AppLock: Sendable {
    /// What a PIN has led to.
    public enum Answer: Sendable, Equatable {
        case right, wrong
        /// The wait after several wrong PINs is not over. The PIN was not looked at, and it does not count.
        case tooEarly
        /// The device does not say what the PIN is, or cannot count the try. Or there is no PIN.
        case unreadable
    }

    private enum Content {
        case off
        case lock(LockState)
        /// There may be a lock.
        case unreadable
    }

    public private(set) var isLocked: Bool
    private var content: Content
    /// When the app has left the screen.
    private var left: Duration?
    private let store: LockStore
    private let uptime: @Sendable () -> Duration

    /// Locked from the start, unless it is certain that there is no lock.
    public init(_ store: LockStore = .ofThisApp) { self.init(store, uptime: Self.deviceUptime) }

    init(_ store: LockStore, uptime: @escaping @Sendable () -> Duration) {
        self.store = store
        self.uptime = uptime
        content = Self.read(store)
        isLocked = true
        begin()
    }

    /// The time since the start of the device, with the time in which it slept. It does not follow the clock that a
    /// person can set.
    private static func deviceUptime() -> Duration {
        .nanoseconds(Int64(clock_gettime_nsec_np(CLOCK_MONOTONIC_RAW)))
    }

    private static func read(_ store: LockStore) -> Content {
        do throws(Failure) {
            return try store.read().map(Content.lock) ?? .off
        } catch {
            return .unreadable
        }
    }

    private mutating func begin() {
        switch content {
        case .off: isLocked = false
        case .unreadable: break
        case .lock(var state):
            // The time starts over with the device, so a wait from before that is counted from now.
            let longest = LockRules.wait(after: state.misses)
            guard rest(of: state) > longest else { return }
            state.until = milliseconds(uptime() + longest)
            content = .lock(state)
            try? store.write(state)
        }
    }

    /// Reads the lock again if that has not worked before. Before the first unlock of the device it cannot.
    public mutating func readAgain() {
        guard !isReadable else { return }
        content = Self.read(store)
        begin()
    }

    // MARK: What there is

    /// Whether there is a PIN. Also true when nobody can tell.
    public var isOn: Bool { if case .off = content { false } else { true } }
    public var isReadable: Bool { if case .unreadable = content { false } else { true } }
    /// How many digits the PIN has.
    public var digits: Int? { state?.digits }
    /// After how many minutes away the app asks for the PIN again.
    public var minutes: Int { state?.minutes ?? LockRules.usualDelay }
    public var usesBiometrics: Bool { state?.usesBiometrics ?? false }
    /// How long the next PIN has to wait.
    public var wait: Duration { state.map(rest) ?? .zero }

    private var state: LockState? { if case .lock(let state) = content { state } else { nil } }

    private func rest(of state: LockState) -> Duration { max(.zero, .milliseconds(state.until) - uptime()) }

    private func milliseconds(_ time: Duration) -> Int { Int(time / .milliseconds(1)) }

    // MARK: Leaving and coming back

    /// The app has left the screen.
    public mutating func leave() {
        if isOn, !isLocked { left = left ?? uptime() }
    }

    /// The app is about to be on the screen again.
    public mutating func comeBack() {
        guard let left else { return }
        self.left = nil
        if isOn, LockRules.locks(after: uptime() - left, minutes: minutes) { isLocked = true }
    }

    // MARK: Opening

    /// Compares a PIN. It opens nothing.
    ///
    /// The try is on the disk before anybody looks at the PIN. So closing the app never gives a try back, and a device
    /// that cannot store anything lets nobody guess.
    public mutating func check(_ pin: String) -> Answer {
        // Without a lock no PIN is right. At a sign-out the PIN goes some seconds before the inventory does.
        guard var state else { return .unreadable }
        guard rest(of: state) == .zero else { return .tooEarly }
        let old = state
        state.misses += 1
        let wait = LockRules.wait(after: state.misses)
        state.until = wait == .zero ? 0 : milliseconds(uptime() + wait)
        do throws(Failure) {
            let proof = try store.proof(of: pin, salt: state.salt)
            try save(state)
            // CryptoKit takes the same time for every wrong PIN.
            guard proof == old.proof else { return .wrong }
        } catch {
            return .unreadable
        }
        forgive()
        return .right
    }

    /// Opens the app after the right PIN, or after the face or the finger of the owner.
    public mutating func open() {
        forgive()
        isLocked = false
    }

    /// The tries before do not count any more. If the disk does not take it, somebody waits once too often.
    private mutating func forgive() {
        guard var state, state.misses > 0 else { return }
        (state.misses, state.until) = (0, 0)
        content = .lock(state)
        try? store.write(state)
    }

    // MARK: Changes

    /// Sets the first PIN or takes the place of the present one. The open app stays open.
    public mutating func choose(_ pin: String) throws(Failure) {
        guard LockRules.length.contains(pin.count), pin.allSatisfy(\.isASCIIDigit), !LockRules.isEasy(pin) else {
            throw .invalidFields
        }
        let salt = SymmetricKey(size: .bits128).withUnsafeBytes { Data($0) }
        try store.makeKey()
        try save(LockState(
            salt: salt, proof: Data(try store.proof(of: pin, salt: salt)), digits: pin.count, minutes: minutes,
            usesBiometrics: usesBiometrics
        ))
    }

    public mutating func change(minutes: Int) throws(Failure) {
        guard var state else { return }
        state.minutes = minutes
        try save(state)
    }

    public mutating func change(usesBiometrics: Bool) throws(Failure) {
        guard var state else { return }
        state.usesBiometrics = usesBiometrics
        try save(state)
    }

    /// Forgets the PIN. A locked app stays locked until `open`, because what is below it can still be there.
    public mutating func remove() throws(Failure) {
        try store.remove()
        content = .off
    }

    private mutating func save(_ state: LockState) throws(Failure) {
        try store.write(state)
        content = .lock(state)
    }
}

extension Character {
    fileprivate var isASCIIDigit: Bool { isASCII && isNumber }
}
