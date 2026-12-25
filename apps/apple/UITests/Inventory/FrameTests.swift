import XCTest

/// The inventories, the tabs and the way out.
final class FrameTests: AppTestCase {
    private var server: StubServer!

    override func setUpWithError() throws {
        try super.setUpWithError()
        server = try startServer()
        launch()
        connect(to: server.address)
    }

    func testANewInventoryOpens() {
        signIn()

        // The only inventory is open, so the button leads to the settings.
        press(button("account"))
        press(button("new-inventory"))
        type("Cabin", into: field("inventory-name"))
        replaceText(of: field("inventory-currency"), with: "CZK")
        press(button("main-action"))

        wait("The sheet stays") { !self.field("inventory-name").exists }
        press(button("account"))
        see(button("inventory-Home"))
        XCTAssertTrue(button("inventory-Cabin").isSelected)
    }

    func testTheTabStaysInAnotherInventory() {
        signIn(with: StubInventario.passwordWithTwoInventories)
        press(button("inventory-Home"))
        press(tab("files"))

        press(button("account"))
        press(button("inventory-Office"))
        wait("Another tab is open") { self.tab("files").isSelected }
        XCTAssertTrue(server.targets.contains { $0.hasPrefix("GET /api/v1/g/office/locations") })
        press(button("account"))
        press(button("inventory-Home"))
        wait("Another tab is open") { self.tab("files").isSelected }

        // The next start leads to the same place, also when the system has ended the app.
        XCUIDevice.shared.press(.home)
        wait("The app stays on the screen") { [.runningBackground, .runningBackgroundSuspended].contains(self.app.state) }
        app.terminate()
        app.launchArguments = []
        app.launch()
        seeInventory()
        wait("Another tab is open") { self.tab("files").isSelected }
    }

    func testAnInvitationLeadsToItsInventory() {
        signIn(with: StubInventario.passwordWithoutInventory)

        press(button("join-inventory"))
        type("\(server.address)/invite/\(StubInventario.invitation)", into: field("invitation"))
        wait("The invitation is missing") { self.app.staticTexts.containing(self.club).firstMatch.exists }
        press(button("main-action"))

        seeInventory()
        XCTAssertTrue(server.targets.contains { $0.hasPrefix("GET /api/v1/g/club/locations") })
    }

    func testASignOutAsksFirst() {
        signIn()
        press(button("account"))

        press(button("sign-out"))
        press(app.alerts.buttons["Cancel"].firstMatch)
        XCTAssertFalse(server.targets.contains("POST /api/v1/auth/logout"))
        press(button("sign-out"))
        press(button("confirm-sign-out"))

        see(field("email"))
        XCTAssertTrue(server.targets.contains("POST /api/v1/auth/logout"))
    }

    func testThePageAndTheSheetStayWhenTheDeviceTurns() {
        signIn()
        press(app.buttons["Example 2"])
        press(button("edit"))
        see(button("close"))

        XCUIDevice.shared.orientation = .landscapeLeft
        wait("The app does not turn") { self.app.frame.width > self.app.frame.height }

        press(button("close"))
        see(button("history"))
        press(tab("places"))
        press(tab("items"))
        see(button("history"))
    }

    private let club = NSPredicate(format: "label CONTAINS 'Club'")

    private func tab(_ name: String) -> XCUIElement { button("tab-\(name)") }
}
