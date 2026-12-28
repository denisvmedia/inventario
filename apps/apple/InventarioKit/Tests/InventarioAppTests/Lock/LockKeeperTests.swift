import Foundation
import InventarioCore
import Testing

@testable import InventarioApp

@Suite(.timeLimit(.minutes(5)))
struct LockKeeperTests {
    private let bench = LockBench()

    /// The prompt runs in a task of its own.
    private func see(_ isMet: () -> Bool) async throws {
        while !isMet() { try await Task.sleep(for: .milliseconds(5)) }
    }

    private func away(_ keeper: LockKeeper, _ duration: Duration) {
        keeper.leave()
        bench.pass(duration)
        keeper.comeBack()
        keeper.begin()
    }

    @Test
    func nothingOpensBeforeTheFirstPin() throws {
        #expect(bench.start().hasOpened)
        try bench.setPin()

        let keeper = bench.start()
        #expect(!keeper.hasOpened)
        #expect(!keeper.open(with: "1379"))
        #expect(keeper.note == .wrong && keeper.proofs == 0)
        #expect(keeper.lock.isLocked && !keeper.hasOpened)
        #expect(keeper.check(LockBench.pin))
        #expect(keeper.lock.isLocked, "The settings ask for the PIN, too")
        #expect(keeper.open(with: LockBench.pin))
        #expect(!keeper.lock.isLocked && keeper.hasOpened && keeper.note == nil)

        away(keeper, .seconds(60))
        #expect(keeper.lock.isLocked)
        #expect(keeper.hasOpened, "What the person has typed is still there")
    }

    @Test
    func theWaitIsShownAndEnds() async throws {
        try bench.setPin()
        let keeper = bench.start()
        for _ in 0..<5 { _ = keeper.check("1379") }
        #expect(keeper.secondsToWait == 30)
        #expect(keeper.waits == 1)
        #expect(String(localized: try #require(keeper.waitText)).contains("0:30"))
        #expect(!keeper.check(LockBench.pin))
        #expect(keeper.waits == 1)

        let count = Task { await keeper.followWait() }
        bench.pass(.seconds(29.5))
        try await see { keeper.secondsToWait == 1 }
        bench.pass(.seconds(1))
        try await see { keeper.secondsToWait == 0 }
        await count.value
        #expect(keeper.waitText == nil)
        #expect(keeper.check(LockBench.pin))
    }

    // MARK: Face ID and Touch ID

    @Test
    func thePromptOpensByItselfOnceForEachLock() async throws {
        try bench.setPin(usesBiometrics: true)
        bench.biometrics.set(.noMatch)
        let keeper = bench.start()
        keeper.begin()
        try await see { bench.biometrics.prompts == 1 && !keeper.isAsking }
        #expect(keeper.lock.isLocked)
        // The prompt has made the app inactive, and now it is back.
        keeper.begin()
        // A second prompt would open in a task of its own.
        try await Task.sleep(for: .milliseconds(100))
        #expect(bench.biometrics.prompts == 1)

        // The person has gone to another app and comes back to the lock.
        bench.biometrics.set(.match)
        away(keeper, .seconds(1))
        try await see { !keeper.lock.isLocked }
        #expect(bench.biometrics.prompts == 2)
        #expect(keeper.hasOpened)
        away(keeper, .seconds(1))
        #expect(!keeper.isAsking && bench.biometrics.prompts == 2, "The app is open")
    }

    /// Otherwise the app would be open when it comes back, however long that takes.
    @Test
    func aMatchAfterTheAppHasLeftOpensNothing() async throws {
        try bench.setPin(usesBiometrics: true)
        bench.biometrics.set(.match, isHeld: true)
        let keeper = bench.start()
        keeper.begin()
        try await see { bench.biometrics.prompts == 1 }
        #expect(keeper.isAsking)
        keeper.leave()
        bench.biometrics.set(.match)
        try await see { !keeper.isAsking }
        #expect(keeper.lock.isLocked)

        bench.biometrics.set(.noMatch)
        keeper.comeBack()
        #expect(keeper.lock.isLocked)
    }

    @Test
    func anotherFaceTurnsItOffAndTheScreenSaysSoOnce() async throws {
        try bench.setPin(usesBiometrics: true)
        bench.biometrics.set(.changed)
        let keeper = bench.start()
        keeper.begin()
        try await see { keeper.note == .changed }
        #expect(keeper.lock.isLocked && !keeper.lock.usesBiometrics)
        #expect(String(localized: try #require(keeper.note).text(.face)).contains("Face\u{A0}ID"))

        let next = bench.start()
        next.begin()
        #expect(!next.isAsking && next.note == nil)
        #expect(bench.biometrics.prompts == 1)
    }

    @Test
    func onlyAMatchTurnsItOn() async throws {
        try bench.setPin()
        let keeper = bench.start()
        for answer in [BiometricAnswer.noMatch, .notEnrolled, .denied, .paused, .failed] {
            bench.biometrics.set(answer)
            #expect(try await keeper.turnOnBiometrics() == answer)
            #expect(!keeper.lock.usesBiometrics)
        }
        bench.biometrics.set(.match)
        #expect(try await keeper.turnOnBiometrics() == .match)
        #expect(bench.start().lock.usesBiometrics)

        // A new PIN keeps it.
        try keeper.choose("135790")
        #expect(bench.start().lock.usesBiometrics)
        try keeper.turnOffBiometrics()
        #expect(!bench.start().lock.usesBiometrics && !bench.biometrics.state.withLock(\.isOn))
    }

    // MARK: Forgetting the PIN

    @Test
    func theScreenStaysUntilTheOldSessionIsGone() throws {
        try bench.setPin(usesBiometrics: true)
        let keeper = bench.start()
        // The device has forgotten the session, and the server has not answered yet.
        try keeper.remove()
        #expect(keeper.lock.isLocked && !keeper.hasOpened && !keeper.lock.isOn)
        #expect(!keeper.open(with: LockBench.pin) && !keeper.open(with: "1379"))
        #expect(keeper.lock.isLocked)
        #expect(!bench.start().lock.isLocked)

        // It also ends when the person has left the app meanwhile.
        keeper.leave()
        keeper.beginAnew()
        #expect(!keeper.lock.isLocked && keeper.hasOpened)
        #expect(keeper.beginnings == 1)
    }

    @Test
    func aLockThatCannotBeReadStaysClosedAndCanBeRemoved() throws {
        try bench.setPin()
        bench.breakLock()
        let keeper = bench.start()
        keeper.begin()
        keeper.readAgain()
        #expect(keeper.lock.isLocked && !keeper.hasOpened && !keeper.lock.isReadable)
        #expect(!keeper.check(LockBench.pin))

        try keeper.remove()
        keeper.beginAnew()
        #expect(keeper.hasOpened && !bench.start().lock.isOn)
    }

    @Test
    func theRowInTheSettingsSaysWhatIsOn() throws {
        #expect(String(localized: bench.start().summary) == "Off")
        try bench.setPin()
        #expect(String(localized: bench.start().summary) == "PIN")
        try bench.setPin(usesBiometrics: true)
        #expect(String(localized: bench.start().summary) == "PIN and Face\u{A0}ID")
    }
}
