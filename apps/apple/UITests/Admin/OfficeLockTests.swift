import XCTest

final class OfficeLockTests: AppTestCase {
    /// The session of an operator ends with the app, and the lock stays.
    func testThePinIsInFrontOfTheAdministration() throws {
        let server = try finish { try await StubOffice.start() }
        launch()
        connect(to: server.address)
        signIn(as: StubOffice.email, with: StubOffice.Course.platformAdmin.rawValue)
        press(button("app-lock"))
        see(app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH 'Inventario Admin asks'")).firstMatch)
        setPin()
        lockRightAway()
        leaveAndComeBack()
        see(lockScreen)
        typeKeys(Self.pin)
        seeNoLock()
        // The PIN on the lock screen also opens the page behind it.
        see(button("change-pin"))

        app.terminate()
        app.launchArguments = []
        app.launch()
        see(lockScreen)
        typeKeys(Self.pin)
        see(field("email"))
        signIn(as: StubOffice.email, with: StubOffice.Course.platformAdmin.rawValue)
        press(button("sign-out"))
        press(app.alerts.buttons["Sign out"])
        see(field("email"))

        app.terminate()
        app.launch()
        see(field("email"))
        XCTAssertFalse(lockScreen.exists)
    }
}
