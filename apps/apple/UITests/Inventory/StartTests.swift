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
        see("Made-up Person")

        press(button("change-server"))
        replaceText(of: field("address"), with: second.address)
        press(button("main-action"))
        press(app.alerts.buttons["Cancel"])
        press(button("cancel"))

        see("Made-up Person")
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
