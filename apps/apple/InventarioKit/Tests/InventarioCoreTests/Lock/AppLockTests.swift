import Foundation
import Synchronization
import Testing

@testable import InventarioCore

struct AppLockTests {
    private let folder: Folder
    private let vault = TestVault()
    private let uptime = Uptime()

    init() throws {
        folder = try Folder()
    }

    /// The lock as a start of the app finds it.
    private func start() -> AppLock {
        AppLock(store) { [uptime] in uptime.value.withLock { $0 } }
    }

    private var store: LockStore { LockStore(installation: Installation(mark: folder.file("mark")), vault: vault) }

    /// A start after somebody has set a PIN.
    private func locked(_ pin: String = "2580") throws -> AppLock {
        var lock = start()
        try lock.choose(pin)
        return start()
    }

    private func pass(_ duration: Duration) {
        uptime.value.withLock { $0 += duration }
    }

    private func miss(_ lock: inout AppLock, times: Int) {
        for _ in 0..<times { #expect(lock.check("0000") == .wrong) }
    }

    @Test
    func asksForThePinAfterAStart() throws {
        var first = start()
        #expect(!first.isOn)
        #expect(!first.isLocked)
        try first.choose("2580")
        #expect(!first.isLocked, "Setting a PIN does not lock the open app")

        var next = start()
        #expect(next.isLocked)
        #expect(next.digits == 4)
        #expect(next.check("2581") == .wrong)
        #expect(next.check("2580") == .right)
        #expect(next.isLocked, "A check opens nothing")
        next.open()
        #expect(!next.isLocked)
    }

    @Test
    func theDeviceNeverHasThePin() throws {
        let pin = "73914682"
        var lock = start()
        try lock.choose(pin)
        #expect(lock.check("73914683") == .wrong)

        #expect(vault.names == ["key", "lock"])
        let stored = try vault.text("lock")
        #expect(!stored.contains(pin) && !stored.contains(Data(pin.utf8).base64EncodedString()))
        // The same PIN has another proof each time.
        try lock.choose(pin)
        #expect(try vault.text("lock") != stored)
        #expect("\(try #require(try store.read()))" == "LockState")
    }

    @Test
    func locksOnlyWhenTheAppWasAwayLongEnough() throws {
        var lock = try locked()
        lock.open()
        lock.leave()
        pass(.milliseconds(59_999))
        lock.comeBack()
        #expect(!lock.isLocked)
        lock.leave()
        pass(.seconds(60))
        lock.comeBack()
        #expect(lock.isLocked)
        lock.open()
        try lock.change(minutes: 0)
        lock.leave()
        lock.comeBack()
        #expect(lock.isLocked, "0 minutes means right away")
    }

    /// The system can say twice that the app has left.
    @Test
    func theTimeAwayBeginsOnce() throws {
        var lock = try locked()
        lock.open()
        lock.leave()
        pass(.seconds(50))
        lock.leave()
        pass(.seconds(10))
        lock.comeBack()
        #expect(lock.isLocked)
    }

    @Test
    func aLockThatWasSetMeanwhileDoesNotCountTheTimeBefore() throws {
        var lock = start()
        lock.leave()
        pass(.seconds(600))
        try lock.choose("2580")
        lock.comeBack()
        #expect(!lock.isLocked)
    }

    @Test
    func wrongPinsCostTimeThatARestartDoesNotGiveBack() throws {
        var lock = try locked()
        miss(&lock, times: 4)
        #expect(lock.wait == .zero)
        miss(&lock, times: 1)
        #expect(lock.wait == .seconds(30))
        #expect(lock.check("2580") == .tooEarly, "The right PIN waits as well")
        #expect(try store.read()?.misses == 5, "A try during the wait does not count")
        #expect(lock.wait == .seconds(30), "It does not make the wait longer")
        pass(.seconds(10))
        lock = start()
        #expect(lock.wait == .seconds(20))
        #expect(lock.check("2580") == .tooEarly)
        pass(.seconds(20))
        miss(&lock, times: 1)
        #expect(lock.wait == .seconds(60))
        pass(.seconds(60))
        #expect(lock.check("2580") == .right)
        #expect(try store.read()?.misses == 0)
        #expect(lock.wait == .zero)
    }

    /// Each miss is on the disk before anybody learns that it was one.
    @Test
    func aRestartAfterEachTryGivesNothingBack() throws {
        var lock = try locked()
        for _ in 0..<5 {
            lock = start()
            miss(&lock, times: 1)
        }
        #expect(start().wait == .seconds(30))
    }

    @Test
    func aRestartOfTheDeviceKeepsTheWaitWithinItsLength() throws {
        var lock = try locked()
        miss(&lock, times: 5)
        uptime.value.withLock { $0 = .milliseconds(500) }
        #expect(start().wait == .seconds(30))
        // The next start of the app does not begin the wait anew.
        pass(.seconds(12))
        #expect(start().wait == .seconds(18))
    }

    @Test
    func aNewPinKeepsTheSettingsAndRemovingItOpensTheApp() throws {
        var lock = try locked()
        try lock.change(minutes: 15)
        try lock.change(usesBiometrics: true)
        try lock.choose("135790")
        lock = start()
        #expect(lock.digits == 6)
        #expect(lock.minutes == 15)
        #expect(lock.usesBiometrics)
        #expect(lock.check("2580") == .wrong)
        #expect(lock.check("135790") == .right)

        try lock.remove()
        #expect(!lock.isOn)
        #expect(lock.isLocked, "What is below can still be there")
        #expect(lock.check("135790") == .unreadable, "Without a lock no PIN is right")
        #expect(vault.names.isEmpty)
        #expect(!start().isLocked)
    }

    @Test
    func aFaceForgivesTheWrongPins() throws {
        var lock = try locked()
        miss(&lock, times: 5)
        lock.open()
        #expect(lock.wait == .zero)
        #expect(start().wait == .zero)
    }

    // MARK: A device that does not answer

    @Test
    func aMissingKeyDoesNotOpenTheApp() throws {
        var lock = try locked()
        try vault.delete("key")

        #expect(lock.check("2580") == .unreadable)
        #expect(lock.isLocked)
        #expect(vault.names == ["lock"], "Nobody makes another key")
        lock = start()
        #expect(lock.isLocked)
        #expect(lock.check("2580") == .unreadable)
    }

    @Test
    func aLockThatCannotBeReadIsClosed() throws {
        _ = try locked()
        vault.set(.locked)
        var lock = start()
        #expect(lock.isLocked && lock.isOn && !lock.isReadable)
        #expect(lock.check("2580") == .unreadable)

        // The person has unlocked the device.
        vault.set(.open)
        lock.readAgain()
        #expect(lock.isLocked && lock.isReadable)
        #expect(lock.check("2580") == .right)

        try vault.write(Data("{}".utf8), as: "lock")
        lock = start()
        lock.readAgain()
        #expect(lock.isLocked && !lock.isReadable)
    }

    @Test
    func anAppWithoutALockOpensAsSoonAsThatIsCertain() throws {
        try Installation(mark: folder.file("mark")).setMark()
        vault.set(.locked)
        var lock = start()
        #expect(lock.isLocked)
        vault.set(.open)
        lock.readAgain()
        #expect(!lock.isLocked && !lock.isOn)
    }

    /// Otherwise every start of the app would give new tries.
    @Test
    func aDeviceThatCannotCountTheTriesAnswersNone() throws {
        var lock = try locked()
        vault.set(.full)
        #expect(lock.check("2580") == .unreadable)
        #expect(lock.check("0000") == .unreadable)
        vault.set(.open)
        #expect(lock.check("2580") == .right)
    }

    @Test
    func aPinThatCannotBeStoredChangesNothing() throws {
        var lock = start()
        vault.set(.full)
        #expect(throws: Failure.storage) { try lock.choose("2580") }
        #expect(!lock.isOn)

        vault.set(.open)
        try lock.choose("2580")
        vault.set(.full)
        #expect(throws: Failure.storage) { try lock.choose("1379") }
        #expect(throws: Failure.storage) { try lock.change(minutes: 0) }
        #expect(lock.minutes == 1)
        vault.set(.broken)
        #expect(throws: Failure.storage) { try lock.remove() }
        #expect(lock.isOn)
        vault.set(.open)
        #expect(lock.check("2580") == .right)
    }

    // MARK: Installations and PINs

    /// Keychain items outlive the app.
    @Test
    func aNewInstallationHasNoLock() throws {
        #expect(try locked().isLocked)
        try FileManager.default.removeItem(at: folder.file("mark"))

        let lock = start()

        #expect(!lock.isLocked && !lock.isOn)
        #expect(vault.names.isEmpty)
    }

    @Test(arguments: ["1111", "1234", "4321", "012345", "123", "123456789", "25a0", "٢٥٨٠", ""])
    func refusesAPin(_ pin: String) {
        var lock = start()
        #expect(throws: Failure.invalidFields) { try lock.choose(pin) }
        #expect(!lock.isOn)
    }

    @Test(arguments: ["2580", "1357", "1123", "9870", "13579024"])
    func takesAPin(_ pin: String) throws {
        var lock = try locked(pin)
        #expect(lock.digits == pin.count)
        #expect(lock.check(pin) == .right)
    }
}

/// How long the device has been running.
private final class Uptime: Sendable {
    let value = Mutex(Duration.seconds(1000))
}
