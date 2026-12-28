import Foundation
import Synchronization

@testable import InventarioApp
@testable import InventarioCore

/// A lock that is kept in memory, and time that passes only when a test says so.
final class LockBench: Sendable {
    static let pin = "2580"

    private let items = Mutex<[String: Data]>([:])
    private let uptime = Mutex(Duration.seconds(1000))
    private let mark = URL.temporaryDirectory.appending(path: "lock-\(UUID().uuidString)")
    let biometrics = TestBiometrics()

    /// The keeper as a start of the app makes it.
    @MainActor
    func start() -> LockKeeper {
        LockKeeper(lock(), biometrics: biometrics)
    }

    private func lock() -> AppLock {
        AppLock(LockStore(installation: Installation(mark: mark), vault: Items(bench: self))) { [self] in
            uptime.withLock { $0 }
        }
    }

    /// Sets a PIN, as an earlier use of the app has done.
    func setPin(minutes: Int = 1, usesBiometrics: Bool = false) throws {
        var lock = lock()
        try lock.choose(Self.pin)
        try lock.change(minutes: minutes)
        try lock.change(usesBiometrics: usesBiometrics)
    }

    func pass(_ duration: Duration) { uptime.withLock { $0 += duration } }

    /// Damages what is stored.
    func breakLock() { items.withLock { $0["lock"] = Data("x".utf8) } }

    deinit { try? FileManager.default.removeItem(at: mark) }

    private struct Items: Vault {
        let bench: LockBench

        func read(_ name: String) -> Data? { bench.items.withLock { $0[name] } }
        func write(_ data: Data, as name: String) { bench.items.withLock { $0[name] = data } }
        func delete(_ name: String) { bench.items.withLock { $0[name] = nil } }
        func clear() { bench.items.withLock { $0 = [:] } }
    }
}

/// Answers at once, or when a test lets it.
final class TestBiometrics: Biometrics {
    struct State {
        var answer = BiometricAnswer.match
        var isHeld = false
        /// How often the prompt has opened.
        var prompts = 0
        var isOn = false
    }

    let state = Mutex(State())
    let kind: BiometricKind? = .face

    func set(_ answer: BiometricAnswer, isHeld: Bool = false) {
        state.withLock { ($0.answer, $0.isHeld) = (answer, isHeld) }
    }

    func turnOn(asking texts: BiometricTexts) async -> BiometricAnswer {
        let answer = await ask(texts)
        state.withLock { $0.isOn = answer == .match }
        return answer
    }

    func ask(_ texts: BiometricTexts) async -> BiometricAnswer {
        state.withLock { $0.prompts += 1 }
        while state.withLock(\.isHeld) { try? await Task.sleep(for: .milliseconds(5)) }
        return state.withLock(\.answer)
    }

    func turnOff() { state.withLock { $0.isOn = false } }

    var prompts: Int { state.withLock(\.prompts) }
}
