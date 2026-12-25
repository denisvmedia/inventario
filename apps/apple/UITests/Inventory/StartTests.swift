import XCTest

final class StartTests: AppTestCase {
    func testAboutOpensBeforeAServerIsChosen() {
        launch()

        press(button("about"))
        press(button("LICENSE"))
        see(app.staticTexts["legal-text"])
        XCTAssertTrue(app.staticTexts["legal-text"].label.contains("PolyForm"))
        app.navigationBars.buttons.firstMatch.tap()
        press(button("THIRD_PARTY_NOTICES"))
        see(app.staticTexts["legal-text"])
    }

    func testAMalformedAddressIsAnErrorWithoutARequest() throws {
        let server = try startServer()
        launch()

        type("127.0.0.1:\(server.port)/?query", into: field("address"))
        press(button("main-action"))

        seeError("Enter an HTTPS server address")
        XCTAssertEqual(server.connectionCount, 0)
        type("x", into: field("address"))
        wait("The error stays after an edit") { !self.error.exists }
    }

    func testReturnOnAWrongAddressKeepsTheKeyboard() {
        launch()
        type("127.0.0.1/?query\n", into: field("address"))
        seeError("Enter an HTTPS server address")
        seeFocus(field("address"))

        app.typeText("\n")
        // The focus goes away before it comes back.
        app.typeText("x")

        wait("The text is not in the field") { (self.field("address").value as? String)?.hasSuffix("queryx") == true }
    }

    /// Large text in landscape leaves the least room above the button.
    func testAnErrorIsAboveTheButtonInLandscape() {
        launch("-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryXXXL", "-AppleLanguages", "(cs)")
        XCUIDevice.shared.orientation = .landscapeLeft
        wait("The app does not turn") { self.app.frame.width > self.app.frame.height }

        type("127.0.0.1:1/?x\n", into: field("address"))

        see(error)
        seeErrorAboveTheButton()
        XCUIDevice.shared.orientation = .portrait
        wait("The app does not turn") { self.app.frame.width < self.app.frame.height }
        XCUIDevice.shared.orientation = .landscapeLeft
        wait("The app does not turn") { self.app.frame.width > self.app.frame.height }
        seeErrorAboveTheButton()

        // On an iPad the whole form is in sight, so there is nothing to move.
        guard UIDevice.current.userInterfaceIdiom == .phone else { return }
        let middle = error.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        middle.press(forDuration: 0.05, thenDragTo: middle.withOffset(CGVector(dx: 0, dy: 150)))
        RunLoop.current.run(until: Date(timeIntervalSinceNow: 1.5))
        XCTAssertGreaterThan(
            error.frame.minY, button("main-action").frame.minY, "The form does not stay where the person puts it"
        )
    }

    /// Compares the frames, because `isHittable` ends the test when it meets a row that moves.
    private func seeErrorAboveTheButton(file: StaticString = #filePath, line: UInt = #line) {
        wait("The error is not between the bar and the button", file: file, line: line) {
            guard self.error.exists, !self.error.frame.isEmpty else { return false }
            return self.error.frame.minY >= self.app.navigationBars.firstMatch.frame.maxY
                && self.error.frame.maxY <= self.button("main-action").frame.minY
        }
    }

    func testEachReasonOfAFailedCheckHasItsText() throws {
        let silent = try finish { try await StubServer() }
        let port = silent.port
        try finish { await silent.stop() }
        let secured = try finish { try await StubServer(tls: TestIdentity.options()) }
        let other = try finish { try await StubServer { _ in .json(#"{"name": "Another program"}"#) } }
        launch()

        for (address, text) in [
            ("http://127.0.0.1:\(port)", "Could not reach the server"),
            ("https://127.0.0.1:\(secured.port)", "certificate"),
            (other.address, "The server sent an unexpected response")
        ] {
            replaceText(of: field("address"), with: address)
            press(button("main-action"))
            seeError(text)
        }
        XCTAssertTrue(field("address").exists)
    }

    func testReturnConnects() throws {
        let server = try startServer()
        launch()

        type("\(server.address)\n", into: field("address"))

        see(field("email"))
        seeFocus(field("email"))
    }

    func testChangingTheServerAsksFirst() throws {
        let (first, second) = (try startServer(), try startServer())
        launch()
        connect(to: first.address)
        signIn()
        press(button("account"))

        press(button("change-server"))
        replaceText(of: field("address"), with: second.address)
        press(button("main-action"))
        press(app.alerts.buttons["Cancel"])
        press(button("cancel"))

        see(button("change-server"))
        XCTAssertFalse(first.targets.contains("POST /api/v1/auth/logout"))

        press(button("change-server"))
        replaceText(of: field("address"), with: second.address)
        press(button("main-action"))
        press(app.alerts.buttons["Change server"])

        see(field("email"))
        seeFocus(field("email"))
        XCTAssertTrue(app.staticTexts.matching(identifier: "server").firstMatch.label.contains(String(second.port)))
        XCTAssertTrue(first.targets.contains("POST /api/v1/auth/logout"))
    }

    func testTheSameServerNeedsNoQuestion() throws {
        let server = try startServer()
        launch()
        connect(to: server.address)

        press(button("change-server"))
        press(button("main-action"))

        see(field("email"))
        XCTAssertFalse(app.alerts.firstMatch.exists)
    }
}
