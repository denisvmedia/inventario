import XCTest

/// The settings of an inventory and its members.
final class InventorySettingsTests: AppTestCase {
    private var server: StubServer!

    override func setUpWithError() throws {
        try super.setUpWithError()
        server = try startServer()
    }

    func testAMemberGetsAnotherRoleAndSomebodyIsInvitedWithALink() {
        launch(on: server.address)
        openSettings()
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
        launch(on: server.address, with: StubInventario.passwordWithTwoInventories)
        wait("Nothing opens") { self.button("inventory-Home").exists || self.button("account").exists }
        if button("inventory-Home").exists { press(button("inventory-Home")) }
        // The Items header can lose the tap as the inventory chooser disappears.
        // Use the system toolbar on Places. FrameTests covers the Items button directly.
        let places = tab("Places")
        press(places)
        wait("Places did not open") { places.isSelected }
        openSettings()
        press(button("inventory-settings"))
        let maintenance = app.switches["section-maintenance"].firstMatch
        scroll(to: maintenance)
        for (value, hidden) in [("0", 1), ("1", 0)] {
            tapSwitch(maintenance)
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

        // A button from the old navigation bar can remain in the accessibility tree
        // while the only remaining inventory opens. Check the switch on the server
        // and use a fresh toolbar before verifying the account.
        wait("Office did not open after deleting Home") {
            self.server.targets.contains("DELETE /api/v1/groups/Home")
                && self.server.targets.contains { $0.hasPrefix("GET /api/v1/g/office/locations") }
                && !self.button("main-action").exists
        }
        let activity = tab("Activity")
        press(activity)
        wait("Activity did not open") { activity.isSelected }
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
