import XCTest

final class OperatorTests: AppTestCase {
    private var server: StubServer!

    override func setUpWithError() throws {
        try super.setUpWithError()
        // XCTest calls this on the main thread, but its declaration does not say so.
        try MainActor.assumeIsolated {
            server = try finish { try await StubOffice.start() }
            launch()
            connect(to: server.address)
        }
    }

    private func signIn(_ course: StubOffice.Course) {
        signIn(as: StubOffice.email, with: course.rawValue)
    }

    private func requests(_ operation: String) -> Int {
        server.targets.count { $0 == "POST \(StubOffice.path)/\(operation)" }
    }

    /// A row of the operator page. SwiftUI makes one element of its name and its value.
    private func row(_ id: String) -> XCUIElement { app.descendants(matching: .any)[id].firstMatch }

    private func see(_ text: String, in id: String, file: StaticString = #filePath, line: UInt = #line) {
        see(row(id), file: file, line: line)
        XCTAssertTrue(row(id).label.contains(text), row(id).label, file: file, line: line)
    }

    func testAnOperatorSignsInAndOut() {
        see("Use an operator account. It is separate from the accounts of the inventories.")
        XCTAssertFalse(button("create-account").exists || button("forgot-password").exists)
        signIn(.platformAdmin)

        press(button("account"))
        see("Platform administrator", in: "role")
        see("Required", in: "two-step")
        see("2026", in: "last-sign-in")
        see("Made-up Operator", in: "operator")
        see(StubOffice.email, in: "operator")
        scroll(to: button("change-server"))
        see(button("change-server"))
        XCTAssertFalse(app.keyboards.firstMatch.exists)

        scroll(to: button("sign-out"))
        press(button("sign-out"))
        press(app.alerts.buttons["Cancel"])
        see(button("sign-out"))
        XCTAssertEqual(requests("logout"), 0)

        scroll(to: button("sign-out"))
        press(button("sign-out"))
        press(app.alerts.buttons["Sign out"])
        seeFocus(field("email"))
        XCTAssertFalse(row("notice").exists)
        XCTAssertEqual(requests("logout"), 1)
    }

    func testAWrongPassword() {
        type(StubOffice.email + "\n", into: field("email"))
        seeFocus(password)
        // Return takes the focus away from the field, and the refusal brings it back.
        password.typeText("wrong\n")

        seeError("The email or the password is wrong.")
        seeFocus(password)
        password.typeText(StubOffice.Course.platformAdmin.rawValue + "\n")
        press(button("account"))
        see(row("role"))
    }

    func testTheSecondStepInLandscape() {
        type(StubOffice.email + "\n", into: field("email"))
        seeFocus(password)
        XCUIDevice.shared.orientation = .landscapeLeft
        wait("The app does not turn") { self.app.frame.width > self.app.frame.height }
        password.typeText(StubOffice.Course.secondStep.rawValue + "\n")

        seeFocus(field("code"))
        // The keyboard leaves little room on an iPhone, and the field and the button have to fit in it.
        wait("The field or the button is not in sight") {
            self.field("code").frame.minY >= self.app.navigationBars.firstMatch.frame.maxY
                && self.field("code").frame.maxY <= self.button("main-action").frame.minY
                && self.button("main-action").frame.maxY <= self.app.keyboards.firstMatch.frame.minY
        }
        if UIDevice.current.userInterfaceIdiom == .phone {
            // In the form it would slide below "Cancel".
            see(app.navigationBars.staticTexts["Verify your sign-in"].firstMatch)
        }
        // The last digit sends the code.
        field("code").typeText(StubOffice.code)

        press(button("account"))
        see("Platform administrator", in: "role")
    }

    func testTheSecondStep() {
        signIn(.secondStep)
        seeFocus(field("code"))
        field("code").typeText("000000")
        see(error)
        seeFocus(field("code"))
        press(button("switch-code"))
        seeFocus(field("code"))
        field("code").typeText(StubOffice.backupCode)
        press(button("main-action"))

        press(button("account"))
        see("Platform administrator", in: "role")
    }

    func testAMissingSecondStepShowsTheCommand() {
        signIn(.noSecondStep)

        seeError("Run this command on the server")
        let command = app.staticTexts["command"].firstMatch
        XCTAssertEqual(command.label, "inventario backoffice mfa setup --email \(StubOffice.email)")
        seeCopyAboveTheButton()
        // It takes two lines on every device. With its padding, one line is 50 points high and two are 72. iOS 26
        // leaves the padding out, and then they are 20 and 40.
        let twoLines: CGFloat = if #available(iOS 27, *) { 60 } else { 35 }
        XCTAssertGreaterThan(command.frame.height, twoLines, "The command is cut")
        press(button("copy"))
        XCTAssertEqual(button("copy").label, "Copied")

        press(button("change-server"))
        press(button("cancel"))
        wait("The server screen stays") { !self.field("address").exists }
        seeNoKeyboard()

        // The command is about the email that was refused.
        type("x", into: field("email"))
        wait("The command stays") { !command.exists && !self.error.exists }
    }

    /// "Copy" is the last part of the error. The keyboard is away, because it would cover the command.
    private func seeCopyAboveTheButton(file: StaticString = #filePath, line: UInt = #line) {
        wait("The command is not in sight", file: file, line: line) {
            guard !self.app.keyboards.firstMatch.exists, self.button("copy").exists else { return false }
            return self.button("copy").frame.maxY <= self.button("main-action").frame.minY
        }
    }

    /// The keyboard would come with the focus, about half a second after the page.
    private func seeNoKeyboard(file: StaticString = #filePath, line: UInt = #line) {
        RunLoop.current.run(until: Date(timeIntervalSinceNow: 2))
        XCTAssertFalse(app.keyboards.firstMatch.exists, "The keyboard is there", file: file, line: line)
    }

    func testTheRoleIsKnownWithoutTheProfile() {
        signIn(.supportAgentLater)
        press(button("account"))

        see(error)
        see("Support agent", in: "role")
        XCTAssertFalse(row("two-step").exists)
        press(button("retry"))
        see("Not required", in: "two-step")
        see("Support agent", in: "role")
    }

    func testAnUnknownRoleIsNotGuessed() {
        signIn(.otherRole)
        see(button("account"))
        XCTAssertFalse(button("new-tenant").exists)
        press(button("account"))

        see("Not required", in: "two-step")
        seeError("role")
        XCTAssertFalse(row("role").exists)
    }

    func testTheSessionIsGoneWhenTheAppEnds() {
        signIn(.platformAdmin)
        see(button("account"))
        app.terminate()
        app.launchArguments = []
        app.launch()

        see(field("email"))
        see(server.address.replacing("http://", with: ""), in: "server")
        XCTAssertFalse(row("notice").exists)
        XCTAssertEqual(requests("refresh"), 0)
    }

    func testASessionThatTheServerHasEnded() {
        signIn(.ended)

        see("Your session has ended", in: "notice")
        seeFocus(field("email"))
    }
}
