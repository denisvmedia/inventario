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

    /// The creation works, and the list after it fails once.
    func testANewInventoryOpens() {
        signIn()

        // The only inventory is open, so the button leads to the settings.
        press(button("account"))
        press(button("open-inventories"))
        press(button("new-inventory"))
        type("Cabin", into: field("inventory-name"))
        replaceText(of: field("inventory-currency"), with: "CZK")
        press(button("main-action"))

        press(button("retry"))
        wait("The sheet stays") { !self.button("retry").exists && !self.button("inventory-Home").exists }
        press(button("account"))
        see(button("inventory-Home"))
        XCTAssertTrue(button("inventory-Cabin").isSelected)
    }

    func testTheTabStaysInAnotherInventory() {
        signIn(with: StubInventario.passwordWithTwoInventories)
        press(button("inventory-Home"))
        press(tab("Files"))

        press(button("account"))
        press(button("inventory-Office"))
        wait("Another tab is open") { self.tab("Files").isSelected }
        XCTAssertTrue(server.targets.contains { $0.hasPrefix("GET /api/v1/g/office/locations") })
        press(button("account"))
        press(button("inventory-Home"))
        wait("Another tab is open") { self.tab("Files").isSelected }

        // The next start leads to the same place, also when the system has ended the app.
        XCUIDevice.shared.press(.home)
        wait("The app stays on the screen") { self.app.state != .runningForeground }
        // XCTest sees the app in the background before the app knows it and saves where the person is.
        RunLoop.current.run(until: Date(timeIntervalSinceNow: 2))
        app.terminate()
        app.launchArguments = []
        app.launch()
        seeInventory()
        wait("Another tab is open") { self.tab("Files").isSelected }
    }

    /// The first look at the invitation fails.
    func testAnInvitationLeadsToItsInventory() {
        signIn(with: StubInventario.passwordWithoutInventory)

        press(button("join-inventory"))
        type("\(server.address)/invite/\(StubInventario.invitation)", into: field("invitation"))
        press(button("retry"))
        wait("The invitation is missing") { self.app.staticTexts.containing(self.club).firstMatch.exists }
        press(button("main-action"))

        seeInventory()
        XCTAssertTrue(server.targets.contains { $0.hasPrefix("GET /api/v1/g/club/locations") })
    }

    func testASignOutAsksFirst() {
        signIn()
        openSettings()
        scroll(to: button("sign-out"))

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
        see(app.buttons["Example 2"])
        // On iOS 26 the tree has the list first, whatever its priority is.
        if #available(iOS 27, *) { checkOrder("'filters'", "'account'", "'search'", "'Example 1'") }
        press(app.buttons["Example 2"])
        press(button("edit"))
        see(button("close"))

        XCUIDevice.shared.orientation = .landscapeLeft
        wait("The app does not turn") { self.app.frame.width > self.app.frame.height }

        press(button("close"))
        see(button("history"))
        press(tab("Places"))
        press(tab("Items"))
        see(button("history"))
    }

    /// VoiceOver goes through the elements in the order of the tree.
    private func checkOrder(_ marks: String...) {
        let tree = app.debugDescription
        let places = marks.compactMap { tree.range(of: $0)?.lowerBound }
        XCTAssertEqual(places.count, marks.count, tree)
        XCTAssertEqual(places, places.sorted(), tree)
    }

    private let club = NSPredicate(format: "label CONTAINS 'Club'")
}
