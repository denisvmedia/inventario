import XCTest

/// What a person does with an item without opening it.
final class ItemActionTests: AppTestCase {
    func testAnItemOfTheListIsSoldAndAnotherGoesToTrash() throws {
        let server = try startServer()
        launch()
        connect(to: server.address)
        signIn()

        choose("Change status", ofItem: "Bicycle")
        press(status("sold"))
        press(button("main-action"))
        see(error)
        reach(field("sale-price"))
        XCTAssertFalse(server.targets.contains("PUT /api/v1/g/home/commodities/2"))
        // The price and its error go away together, while the form still wants to show them.
        press(status("stolen"))
        wait("The price stays") { !self.field("sale-price").exists && !self.error.exists }
        press(button("main-action"))
        wait("The status is not sent") { server.targets.contains("PUT /api/v1/g/home/commodities/2") }
        wait("The form stays") { !self.button("main-action").exists }

        choose("Move to Trash", ofItem: "Coffee table")
        press(button("confirm-trash"))
        wait("The item does not go to Trash") { server.targets.contains("DELETE /api/v1/g/home/commodities/4") }
        see(app.staticTexts["Moved to Trash"].firstMatch)
    }

    private func status(_ name: String) -> XCUIElement { app.descendants(matching: .any)["status-\(name)"].firstMatch }

    private func choose(_ entry: String, ofItem name: String) {
        see(item(name))
        wait("The list cannot be pressed") {
            let notNow = self.button("Not Now")
            if notNow.exists { notNow.tap() }
            return self.item(name).isHittable
        }
        item(name).press(forDuration: 1)
        press(app.buttons[entry].firstMatch)
    }
}
