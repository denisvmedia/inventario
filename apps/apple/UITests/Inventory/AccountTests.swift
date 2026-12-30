import XCTest

/// The settings and the pages of the account.
final class AccountTests: AppTestCase {
    private var server: StubServer!

    override func setUpWithError() throws {
        try super.setUpWithError()
        server = try startServer()
    }

    private func openTheSettings(with password: String = StubInventario.password) {
        launch(on: server.address, with: password)
        openSettings()
    }

    func testTheNameChangesEverywhereAndTheDevicesBeginWithThisOne() {
        openTheSettings()
        press(button("open-account"))
        press(button("edit-profile"))
        replaceText(of: field("name"), with: "Another Name")
        press(button("main-action"))
        wait("The name is the old one") { self.app.staticTexts["account-name"].label == "Another Name" }

        scroll(to: button("devices"))
        press(button("devices"))
        see(element("this-device"))
        XCTAssertLessThan(element("this-device").frame.minY, element("device").frame.minY)
        press(button("end-session"))
        press(button("confirm"))
        wait("The device stays") { self.app.buttons.matching(identifier: "end-session").count == 1 }
        XCTAssertTrue(server.targets.contains("DELETE /api/v1/users/me/sessions/3"))

        goBack()
        goBack()
        wait("The name is the old one") { self.button("open-account").label.contains("Another Name") }
    }

    func testTheSecondStepIsSetUpAndIsAskedForAfterANewPassword() {
        openTheSettings()
        press(button("open-account"))
        scroll(to: button("two-step"))
        press(button("two-step"))
        press(button("set-up"))
        let picture = element("authenticator-qr")
        see(picture)
        XCTAssertEqual(picture.label, "Authenticator QR code")
        XCTAssertTrue((picture.value as? String ?? "").isEmpty)
        see(element("secret"))
        scroll(to: field("code"))
        type("111111", into: field("code"))
        press(button("main-action"))
        seeError("The code is wrong or was already used.")
        replaceText(of: field("code"), with: StubInventario.code)
        press(button("main-action"))
        wait("The codes are missing") { self.element("backup-codes").label.contains(StubAccount.backupCodes[5]) }
        // Nothing but the button closes the only page that has them.
        app.navigationBars.matching(identifier: "Backup codes").firstMatch.swipeDown(velocity: .fast)
        XCTAssertTrue(element("backup-codes").isHittable)
        press(button("main-action"))
        wait("It is not on") { self.element("two-step-state").label.contains("6") }
        goBack()
        wait("The page before does not know it") { self.button("two-step").label.contains("6") }

        // The sign-in with this password leads to the second step.
        press(button("change-password"))
        let notice = element("notice")
        see(notice)
        XCTAssertTrue(notice.label.contains("This device signs in again and asks for a code."))
        type("wrong", into: app.secureTextFields["current-password"])
        type(StubInventario.passwordWithSecondStep, into: app.secureTextFields["new-password"])
        press(button("main-action"))
        seeError("password")
        replaceText(of: app.secureTextFields["current-password"], with: StubInventario.password)
        press(button("main-action"))

        seeFocus(field("code"))
        app.typeText(StubInventario.code)
        seeInventory()
    }

    /// The server asks for the password before it turns the second step off.
    func testAnAccountWithoutAPasswordGetsOneBeforeTheSecondStepGoes() {
        openTheSettings(with: StubInventario.passwordOfAProvider)
        press(button("open-account"))
        scroll(to: button("two-step"))
        press(button("two-step"))
        see(button("new-codes"))
        XCTAssertFalse(button("turn-off").exists)
        press(button("change-password"))
        type(StubInventario.password, into: app.secureTextFields["new-password"])
        press(button("main-action"))
        see(button("turn-off"))
        XCTAssertFalse(button("change-password").exists)
    }

    func testATokenIsShownOnceAndACopyArrives() {
        openTheSettings()
        press(button("open-account"))
        scroll(to: button("access-tokens"))
        press(button("access-tokens"))
        press(button("create-token"))
        type("Scanner\n", into: field("token-name"))
        scroll(to: password)
        type(StubInventario.password, into: password)
        press(button("main-action"))
        wait("The secret is missing") { self.element("secret").label.hasPrefix("inv_") }
        press(button("main-action"))
        see("Leave without copying the token?")
        press(app.alerts.buttons["Cancel"])
        see(element("secret"))
        press(button("copy"))
        press(button("main-action"))
        see(element("token"))
        XCTAssertFalse(element("secret").exists)

        goBack()
        scroll(to: button("personal-export"))
        press(button("personal-export"))
        press(button("request-copy"))
        // The page asks again by itself until the archive is ready.
        press(button("download-copy"))
        wait("Nothing asks where to save the archive") {
            self.app.navigationBars["FullDocumentManagerViewControllerNavigationBar"].exists
        }
    }

    func testTheAccountIsDeletedWithItsPassword() {
        openTheSettings()
        scroll(to: button("delete-account"))
        press(button("delete-account"))
        press(button("copy-first"))
        see(button("request-copy"))
        goBack()

        scroll(to: button("delete-account"))
        press(button("delete-account"))
        seeFocus(password)
        type("wrong", into: password)
        press(button("main-action"))
        seeError("not your current password")

        replaceText(of: password, with: StubInventario.password)
        press(button("main-action"))

        see(field("email"))
    }

    func testADeletionAsksForAPasswordThatTheAccountHasGotMeanwhile() {
        openTheSettings(with: StubInventario.passwordOfAProvider)
        scroll(to: button("delete-account"))
        press(button("delete-account"))
        wait("The account needs no password") { self.button("main-action").isEnabled }
        XCTAssertFalse(password.exists)
        see("Your account has no password, so none is needed.")

        press(button("main-action"))
        seeFocus(password)
        type(StubInventario.password, into: password)
        press(button("main-action"))
        see(field("email"))
    }

    private func element(_ id: String) -> XCUIElement { app.descendants(matching: .any)[id].firstMatch }
}
