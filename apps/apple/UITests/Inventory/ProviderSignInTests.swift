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
        XCTAssertEqual(button("provider-oidc").label, "Continue with Sample ID")
        XCTAssertFalse(app.keyboards.firstMatch.waitForExistence(timeout: 2), "The keyboard can hide the provider")

        visitProvider()
        press(app.systemButton("Close", "Закрыть"))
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
        openConnections()
        showAction("connect-oidc", in: "P20-provider-offer")
        XCTAssertEqual(button("connect-oidc").label, "Connect, Sample ID")
        press(button("connect-oidc"))
        press(springboard.systemButton("Continue", "Продолжить"))
        press(app.webViews.links["Open Inventario"].firstMatch)
        let email = app.staticTexts["linked-email-oidc"].firstMatch
        see(email)
        XCTAssertEqual(email.label, "Email")
        XCTAssertEqual(email.value as? String, "linked@example.org")
        showAction("disconnect-oidc", in: "P21-connected-accounts")
        XCTAssertEqual(button("disconnect-oidc").label, "Disconnect, Sample ID")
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
        see(button("edit-profile"))
        wait("The account page has not loaded") {
            server.targets.contains("GET /api/v1/auth/oauth/mobile/providers")
        }
        // The provider row would be between Two-step sign-in and Devices. A short screen can
        // leave all three rows outside the list's loaded cells.
        scroll(to: button("two-step"))
        see(button("two-step"))
        scroll(to: button("devices"))
        see(button("devices"))
        XCTAssertFalse(button("connected-accounts").exists)
    }

    /// Optional local run with the repository's OIDC fixture and a fresh, seeded in-memory Inventario.
    func testRealProviderRoundTrip() throws {
        guard let address = ProcessInfo.processInfo.environment["INVENTARIO_TEST_OIDC"],
              address.hasPrefix("http://127.0.0.1:"), UInt16(address.dropFirst("http://127.0.0.1:".count)) != nil
        else { throw XCTSkip("No loopback OIDC test fixture") }
        launch(on: address, as: ScenarioTestCase.Seed.owner, with: ScenarioTestCase.Seed.password)
        openConnections()
        scroll(to: button("connect-oidc"))
        press(button("connect-oidc"))
        press(springboard.systemButton("Continue", "Продолжить"))
        press(app.webViews.links["Open Inventario"].firstMatch)
        showAction("disconnect-oidc", in: "P22-linked-oidc")

        // A fresh start resets the local app. The provider should now open that same account.
        app.terminate()
        launch()
        connect(to: address)
        visitProvider()
        press(app.webViews.links["Open Inventario"].firstMatch)
        openConnections()
        scroll(to: button("disconnect-oidc"))
        press(button("disconnect-oidc"))
        press(button("confirm"))
        see(button("connect-oidc"))
    }

    private func showAction(_ identifier: String, in picture: String) {
        // At the largest text size the success banner can cover Disconnect
        // while XCTest already considers the button hittable.
        let banner = app.staticTexts["banner"].firstMatch
        wait("The connection banner stayed over the provider row") { !banner.exists }
        let action = button(identifier)
        scroll(to: action)
        reach(action)
        // The collapsed tab bar can overlap the text even when the button accepts a tap.
        let bar = app.tabBars.firstMatch
        if UIDevice.current.userInterfaceIdiom == .phone, bar.exists, bar.frame.minY > app.frame.midY,
           action.frame.maxY > bar.frame.minY {
            app.swipeUp(velocity: .slow)
            reach(action)
            XCTAssertLessThanOrEqual(action.frame.maxY, bar.frame.minY)
        }
        keepPicture(picture)
    }

    private func openConnections() {
        seeInventory()
        openSettings()
        press(button("open-account"))
        see(button("edit-profile"))
        scroll(to: button("connected-accounts"))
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
