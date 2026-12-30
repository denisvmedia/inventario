import XCTest

/// Exercise the routes as the owner of the seeded inventory without changing the shared server.
final class InventoryToolsTests: ScenarioTestCase {
    func testOwnerCanOpenTheInventoryListAndReopenItAfterClosing() {
        launch(on: server, as: Seed.owner, with: Seed.password)
        seeInventory()
        press(button("account"))
        see(button("settings"))
        press(button("close-inventories"))
        wait("The inventory list stayed open") { !self.button("close-inventories").exists }

        press(button("account"))
        press(button("settings"))
        see(button("open-account"))
    }

    private func openPage(_ page: String) {
        launch(on: server, as: Seed.owner, with: Seed.password)
        seeInventory()
        openSettings()
        press(button("inventory-settings"))
        reveal(button(page))
        press(button(page))
    }

    /// These lists have no action bar. Asking for its frame would make XCTest wait for it on every row.
    private func reveal(_ element: XCUIElement) {
        for _ in 0..<6 {
            if element.exists && element.isHittable { return }
            app.swipeUp()
        }
    }

    func testOwnerCanInspectProvidersAndCancelAnEdit() throws {
        let address = server
        try finish { try await WebStep.allowInventoryProviders(false, on: address) }
        openPage("recognition")
        see("Your organization chooses the provider for all inventories.")
        XCTAssertFalse(button("mode-custom").exists)
        try finish { try await WebStep.allowInventoryProviders(true, on: address) }
        defer {
            do { try finish { try await WebStep.allowInventoryProviders(false, on: address) } } catch {
                XCTFail("Could not restore the organization policy: \(error)")
            }
        }
        goBack()
        press(button("recognition"))
        see(app.descendants(matching: .any)["provider-source"].firstMatch)
        for mode in ["inherit", "custom", "off"] { see(button("mode-\(mode)")) }
        keepPicture("I20-recognition")
        press(button("mode-custom"))
        see(field("provider-model"))
        keepPicture("I21-provider-form")
        press(button("cancel"))
        see(button("mode-inherit"))
    }

    func testDeliveryUsesTheOpenInventoryAndAllTemplates() throws {
        let place = try finish { [server] in try await WebStep.s13(server) }
        openPage("delivery")
        let address = app.staticTexts["delivery-address"].firstMatch
        see(address)
        XCTAssertEqual(address.label, "\(server)/api/v1/g/\(place.slug)/intake")
        keepPicture("I22-delivery")
        for key in [
            "title", "document_id", "source_system", "source_name", "source_url", "seller",
            "purchase_date", "asset_id", "amount", "warranty_expires_at", "document_type", "serial_number", "notes"
        ] {
            let value = app.staticTexts["delivery-\(key)"].firstMatch
            reveal(value)
            see(value)
            XCTAssertFalse(value.label.isEmpty)
        }
        keepPicture("I23-paperless-templates")
    }

    func testCurrencyFormRefusesAnInvalidRate() {
        openPage("currency")
        see(field("new-currency"))
        keepPicture("I24-currency")
        type("JPY", into: field("new-currency"))
        type("0", into: field("exchange-rate"))
        XCTAssertFalse(button("main-action").isEnabled)
    }
}
