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
        press(app.systemButton("Close", "Закрыть"))
        seeError("Sign-in was canceled")

        visitProvider()
        press(app.webViews.links["Open Inventario"].firstMatch)
        seeFocus(field("code"))
        field("code").typeText(StubInventario.code)
        seeInventory()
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
