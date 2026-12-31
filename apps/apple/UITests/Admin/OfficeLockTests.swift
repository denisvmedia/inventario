import XCTest

final class OfficeLockTests: AppTestCase {
    /// The PIN protects the session on the next launch. Signing out removes them both.
    func testThePinIsInFrontOfTheAdministration() throws {
        let server = try finish { try await StubOffice.start() }
        launch()
        connect(to: server.address)
        signIn(as: StubOffice.email, with: StubOffice.Course.platformAdmin.rawValue)
        press(button("account"))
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
        app.launchForTest()
        see(lockScreen)
        typeKeys(Self.pin)
        wait("The PIN did not restore the operator session") {
            self.button("account").exists || self.button("app-lock").exists
        }
        if !button("app-lock").exists { press(button("account")) }
        // The restored profile adds rows as it loads. XCTest can report Sign out
        // as hittable while most of it is still below the bottom of the window.
        see(app.descendants(matching: .any)["last-sign-in"].firstMatch)
        let signOut = button("sign-out")
        scroll(to: signOut)
        if signOut.frame.maxY > app.frame.maxY { app.scrollPage(towardTop: false) }
        checkFrame(signOut)
        press(signOut)
        press(app.alerts.buttons["Sign out"])
        see(field("email"))

        app.terminate()
        app.launch()
        see(field("email"))
        XCTAssertFalse(lockScreen.exists)
    }
}
