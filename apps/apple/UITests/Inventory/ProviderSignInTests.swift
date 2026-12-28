import XCTest

/// The way through the sheet of the system. Nothing but a real one shows that a tap on the return page ends it.
final class ProviderSignInTests: AppTestCase {
    private let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")

    func testAProviderAfterACancelAndThenTheSecondStep() throws {
        let server = try startServer(offersProvider: true)
        launch()
        type(server.address, into: field("address"))
        press(button("main-action"))
        see(button("provider-oidc"))
        XCTAssertFalse(app.keyboards.firstMatch.waitForExistence(timeout: 2), "The keyboard can hide the provider")

        visitProvider()
        press(app.systemButton("Close"))
        seeError("Sign-in was canceled")

        visitProvider()
        press(app.webViews.links["Open Inventario"].firstMatch)
        seeFocus(field("code"))
        field("code").typeText(StubInventario.code)
        seeInventory()
    }

    func testConnectThenDisconnectInTheAccount() throws {
        let server = try startServer(offersProvider: true)
        launch(on: server.address)
        seeInventory()
        openSettings()
        press(button("open-account"))
        press(button("connected-accounts"))
        see(button("connect-oidc"))
        keepPicture("P20-provider-offer")
        press(button("connect-oidc"))
        press(springboard.systemButton("Continue", "Продолжить"))
        press(app.webViews.links["Open Inventario"].firstMatch)
        see("linked@example.org")
        keepPicture("P21-connected-accounts")
        press(button("disconnect-oidc"))
        press(button("confirm"))
        see(button("connect-oidc"))
        XCTAssertTrue(server.targets.contains("DELETE /api/v1/auth/oauth/oidc"))
    }

    func testNoProviderAndNoIdentityMeansNoAccountRow() throws {
        let server = try startServer()
        launch(on: server.address)
        seeInventory()
        openSettings()
        press(button("open-account"))
        see(button("devices"))
        wait("The account page has not loaded") {
            server.targets.contains("GET /api/v1/auth/oauth/mobile/providers")
        }
        XCTAssertFalse(button("connected-accounts").exists)
    }

    /// Optional local run with the repository's OIDC fixture and a fresh, seeded in-memory Inventario.
    func testRealProviderRoundTrip() throws {
        guard let address = ProcessInfo.processInfo.environment["INVENTARIO_TEST_OIDC"],
              address.hasPrefix("http://127.0.0.1:"), UInt16(address.dropFirst("http://127.0.0.1:".count)) != nil
        else { throw XCTSkip("No loopback OIDC test fixture") }
        launch(on: address, as: ScenarioTestCase.Seed.owner, with: ScenarioTestCase.Seed.password)
        openConnections()
        press(button("connect-oidc"))
        press(springboard.systemButton("Continue", "Продолжить"))
        press(app.webViews.links["Open Inventario"].firstMatch)
        see(button("disconnect-oidc"))
        keepPicture("P22-linked-oidc")

        // A fresh start resets the local app. The provider should now open that same account.
        app.terminate()
        launch()
        connect(to: address)
        visitProvider()
        press(app.webViews.links["Open Inventario"].firstMatch)
        openConnections()
        press(button("disconnect-oidc"))
        press(button("confirm"))
        see(button("connect-oidc"))
    }

    private func openConnections() {
        seeInventory()
        openSettings()
        press(button("open-account"))
        press(button("connected-accounts"))
    }

    /// A redirect on newer servers closes the sheet without a tap on a return page.
    func testARedirectLeadsStraightToTheSecondStep() throws {
        let server = try finish { try await StubInventario.start(offersProvider: true, redirects: true) }
        launch()
        connect(to: server.address)
        press(button("provider-oidc"))
        press(springboard.systemButton("Continue", "Продолжить"))
        seeFocus(field("code"))
        XCTAssertFalse(app.webViews.links["Open Inventario"].firstMatch.exists)
        field("code").typeText(StubInventario.code)
        seeInventory()
    }

    /// iOS asks each time whether the app may use the page.
    private func visitProvider() {
        press(button("provider-oidc"))
        press(springboard.systemButton("Continue", "Продолжить"))
        see(app.webViews.links["Open Inventario"].firstMatch)
    }
}
