import XCTest

/// The settings of an inventory and its members.
final class InventorySettingsTests: AppTestCase {
    private var server: StubServer!

    override func setUpWithError() throws {
        try super.setUpWithError()
        server = try startServer()
        launch()
        connect(to: server.address)
    }

    func testAMemberGetsAnotherRoleAndSomebodyIsInvitedWithALink() {
        signIn()
        openSettings()
        scroll(to: button("members"))
        press(button("members"))

        let partner = button("member-partner")
        see(partner)
        // The person cannot change their own row.
        XCTAssertFalse(button("member-user").exists)
        for role in ["viewer", "user"] {
            press(partner)
            press(button("role-\(role)"))
            press(button("main-action"))
            wait("The role stays") { partner.label.contains(role == "viewer" ? "Viewer" : "Editor") }
        }

        press(button("invite"))
        press(button("main-action"))
        let sheet = app.otherElements["ActivityListView"].firstMatch
        see(sheet)
        XCTAssertTrue(server.targets.contains("POST /api/v1/groups/Home/invites"))
        closeTheShareSheet(sheet)

        press(button("invitation"))
        see(button("share-invitation"))
        press(button("withdraw"))
        wait("The invitation stays") { !self.button("invitation").exists }
    }

    func testASectionIsHiddenAndAnInventoryIsDeletedByItsName() {
        signIn(with: StubInventario.passwordWithTwoInventories)
        wait("Nothing opens") { self.button("inventory-Home").exists || self.button("account").exists }
        if button("inventory-Home").exists { press(button("inventory-Home")) }
        openSettings()
        scroll(to: button("inventory-settings"))
        press(button("inventory-settings"))
        let maintenance = app.switches["section-maintenance"].firstMatch
        scroll(to: maintenance)
        for (value, hidden) in [("0", 1), ("1", 0)] {
            // The element of the row is wider than the switch at its end.
            maintenance.coordinate(withNormalizedOffset: CGVector(dx: 0.95, dy: 0.5)).tap()
            wait("The switch is not saved") {
                maintenance.value as? String == value
                    && self.server.requests.filter { $0.method == "PUT" }.last.map {
                        $0.text.contains("maintenance") == (hidden == 1)
                    } == true
            }
        }

        scroll(to: button("delete-inventory"))
        press(button("delete-inventory"))
        type("Homes", into: field("confirm-name"))
        type(StubInventario.password, into: password)
        press(button("main-action"))
        seeError("Check the values")
        XCTAssertFalse(server.targets.contains("DELETE /api/v1/groups/Home"))
        replaceText(of: field("confirm-name"), with: "Home")
        press(button("main-action"))

        // The only one that is left opens.
        wait("The inventory is still there") { !self.button("main-action").exists && self.button("account").exists }
        press(button("account"))
        see(button("open-account"))
        XCTAssertTrue(button("open-inventories").label.contains("Office"))
    }

    /// On an iPhone it is a sheet with a button, and on an iPad a popover, which goes away with a tap next to it.
    private func closeTheShareSheet(_ sheet: XCUIElement) {
        let close = app.buttons["header.closeButton"].firstMatch
        if close.exists { close.tap() } else { app.coordinate(withNormalizedOffset: CGVector(dx: 0.02, dy: 0.5)).tap() }
        wait("The share sheet stays") { !sheet.exists }
    }
}
