import XCTest

final class SignInTests: AppTestCase {
    private var server: StubServer!

    override func setUpWithError() throws {
        try super.setUpWithError()
        server = try startServer()
        launch()
        connect(to: server.address)
    }

    func testTheKeyboardIsGoneAfterASignIn() {
        type(StubInventario.email + "\n", into: field("email"))
        seeFocus(password)
        password.typeText(StubInventario.password + "\n")

        seeInventory()
        wait("The keyboard stays") { !self.app.keyboards.firstMatch.exists }
        app.terminate()
        app.launchArguments = []
        app.launch()
        seeInventory()
    }

    func testAWrongPasswordIsCleared() {
        signIn(with: "wrong")

        see(error)
        XCTAssertFalse(button("main-action").isEnabled)
        seeFocus(password)
        password.typeText(StubInventario.password)
        press(button("main-action"))
        seeInventory()
    }

    func testThePasswordCanBeShownWhileItIsTyped() {
        type(StubInventario.email, into: field("email"))
        type("Pass", into: password)
        press(button("show-password"))
        seeFocus(field("password"))
        field("password").typeText("word1")
        XCTAssertEqual(field("password").value as? String, StubInventario.password)
        press(button("show-password"))
        see(password)
        press(button("main-action"))
        seeInventory()
    }

    func testTheSecondStep() {
        signIn(with: StubInventario.passwordWithSecondStep)
        seeFocus(field("code"))
        field("code").typeText("12ab")
        wait("The code has a letter") { self.field("code").value as? String == "12" }
        field("code").typeText("0000")
        see(error)
        seeFocus(field("code"))
        press(button("switch-code"))
        press(button("cancel"))
        seeFocus(password)
        XCTAssertEqual(field("email").value as? String, StubInventario.email)

        password.typeText(StubInventario.passwordWithSecondStep)
        press(button("main-action"))
        seeFocus(field("code"))
        // The last digit sends it.
        field("code").typeText(StubInventario.code)
        seeInventory()
    }

    func testTheTabKeyGoesToThePassword() throws {
        try XCTSkipUnless(UIDevice.current.userInterfaceIdiom == .pad, "The keyboard of an iPhone has no Tab key.")
        type(StubInventario.email, into: field("email"))
        let isSmall = min(app.frame.width, app.frame.height) < 800
        try XCTSkipIf(isSmall, "The keyboard of an iPad mini has no Tab key.")
        press(app.keyboards.buttons["tab"])
        seeFocus(password)
        password.typeText(StubInventario.password)
        // The key writes a tab, which must not get into the password.
        press(app.keyboards.buttons["tab"])
        press(button("main-action"))
        seeInventory()
    }

    func testTheWholeFormForAnAccountIsInSight() throws {
        try XCTSkipUnless(UIDevice.current.userInterfaceIdiom == .pad, "An iPhone has no room for it.")
        press(button("create-account"))
        seeFocus(field("new-name"))
        wait("The last field is not in sight") { self.field("invitation").isHittable }
    }

    func testAFieldShowsWhatItsFormTakes() {
        press(button("create-account"))
        type(String(repeating: "n", count: 98), into: field("new-name"))
        field("new-name").typeText("ame")
        wait("The name is too long") { (self.field("new-name").value as? String)?.count == 100 }
    }

    func testABackupCode() {
        signIn(with: StubInventario.passwordWithSecondStep)
        seeFocus(field("code"))
        press(button("switch-code"))
        seeFocus(field("code"))
        field("code").typeText(StubInventario.backupCode)
        press(button("main-action"))
        seeInventory()
    }

    func testTheAnswerOfASignInLeavesTheKeyboardToASheet() {
        // The answer waits for this also after a failure.
        addTeardownBlock { StubInventario.refuse() }
        signIn(with: StubInventario.heldWrongPassword)
        press(button("forgot-password"))
        seeFocus(field("reset-email"))

        StubInventario.refuse()
        RunLoop.current.run(until: Date(timeIntervalSinceNow: 2))

        seeFocus(field("reset-email"))
        press(button("cancel"))
        see(error)
    }

    func testAForgottenPassword() {
        type(StubInventario.email, into: field("email"))
        press(button("forgot-password"))
        see(field("reset-email"))
        XCTAssertEqual(field("reset-email").value as? String, StubInventario.email)
        press(app.buttons.matching(identifier: "main-action").element(boundBy: 1))

        press(app.alerts.buttons.firstMatch)
        XCTAssertTrue(server.targets.contains("POST /api/v1/forgot-password"))
        seeFocus(password)
    }

    func testAFieldInASheetStaysInSightInLandscape() {
        type(StubInventario.email, into: field("email"))
        press(button("forgot-password"))
        seeFocus(field("reset-email"))
        XCUIDevice.shared.orientation = .landscapeLeft
        wait("The app does not turn") { self.app.frame.width > self.app.frame.height }
        wait("The field is covered") { self.field("reset-email").isHittable }
        press(app.buttons.matching(identifier: "main-action").element(boundBy: 1))
        press(app.alerts.buttons.firstMatch)
        XCTAssertTrue(server.targets.contains("POST /api/v1/forgot-password"))
    }

    func testARefusedPasswordOfANewAccount() {
        press(button("create-account"))
        seeFocus(field("new-name"))
        field("new-name").typeText("active\n")
        seeFocus(field("new-email"))
        field("new-email").typeText("new@example.org\n")
        typeNewPassword("short")
        app.typeText("\n")
        seeFocus(field("invitation"))
        seeError("Use at least 8 characters.")
        let create = app.buttons.matching(identifier: "main-action").element(boundBy: 1)
        XCTAssertFalse(create.isEnabled)

        replaceText(of: newPassword, with: StubInventario.commonPassword)
        press(create)

        seeError("This is one of the most common passwords")
        XCTAssertEqual(field("new-email").value as? String, "new@example.org")
    }

    func testASheetStaysWhileItsRequestIsUnderWay() {
        press(button("create-account"))
        seeFocus(field("new-name"))
        field("new-name").typeText(StubInventario.patientPerson + "\n")
        seeFocus(field("new-email"))
        field("new-email").typeText("new@example.org\n")
        typeNewPassword("Password3")

        press(app.buttons.matching(identifier: "main-action").element(boundBy: 1))

        wait("Cancel can be pressed") { !self.button("cancel").isEnabled }
        app.navigationBars["Create account"].swipeDown(velocity: .fast)
        XCTAssertTrue(field("new-name").waitForExistence(timeout: 2))
        XCTAssertEqual(field("new-name").value as? String, StubInventario.patientPerson)
    }

    func testANewAccount() {
        press(button("create-account"))
        seeFocus(field("new-name"))
        field("new-name").typeText("active\n")
        seeFocus(field("new-email"))
        field("new-email").typeText("new@example.org\n")
        typeNewPassword("Password3")
        app.typeText("\n")
        seeFocus(field("invitation"))
        field("invitation").typeText("https://other.example/invite/\(StubInventario.invitation)")
        seeError("This is not an invitation from this server")
        let create = app.buttons.matching(identifier: "main-action").element(boundBy: 1)
        XCTAssertFalse(create.isEnabled)
        XCTAssertFalse(server.targets.contains("POST /api/v1/register"))

        replaceText(of: field("invitation"), with: "\(server.address)/invite/\(StubInventario.invitation)")
        press(create)

        see(app.alerts.staticTexts["The account is ready. Sign in."])
        press(app.alerts.buttons.firstMatch)
        XCTAssertEqual(field("email").value as? String, "new@example.org")
        seeFocus(password)
    }
}
