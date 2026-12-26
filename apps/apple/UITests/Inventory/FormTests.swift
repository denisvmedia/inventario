import XCTest

/// A form when something goes wrong: the app ends, an answer gets lost, a file does not arrive.
final class FormTests: AppTestCase {
    func testALostAnswerGivesOneItemAndEveryFileArrives() throws {
        let world = StubInventario.World()
        let (forms, files) = (world.forms, world.files)
        let server = try finish { try await StubInventario.start(in: world) }
        launch("-inventario-sample-photo")
        connect(to: server.address)
        signIn()
        openForm()
        type("Cordless drill", into: field("form-name"))
        press(button("add-files"))
        press(app.buttons["Choose a photo"].firstMatch)
        see(app.descendants(matching: .any)["form-file"].firstMatch)

        forms.next("POST promote", .lostAnswer)
        press(button("main-action"))
        seeNotice("Saving was interrupted")
        XCTAssertFalse(field("form-name").isEnabled)
        XCTAssertEqual(button("main-action").label, "Try again")

        // The same request goes out again after a restart.
        app.terminate()
        app.launchArguments = []
        app.launch()
        seeNotice("Saving was interrupted")
        press(button("main-action"))
        wait("The page of the item does not open") {
            self.app.staticTexts["item-name"].firstMatch.exists
                && self.app.staticTexts["item-name"].firstMatch.label == "Cordless drill"
        }
        XCTAssertEqual(forms.items.count, 1)
        XCTAssertEqual(files.names(of: forms.items[0]), ["Sample photo.jpeg"])
    }

    func testAFormAsksBeforeItIsLost() throws {
        let server = try startServer()
        launch()
        connect(to: server.address)
        signIn()

        // Without a change it just goes away.
        openForm()
        press(button("close"))
        wait("The form stays") { !self.field("form-name").exists }

        openForm()
        press(button("form-area"))
        press(button("area-office"))
        press(app.descendants(matching: .any)["purchase"].firstMatch)
        type("12,5", into: field("form-price"))
        press(button("main-action"))
        // The name comes before the price.
        seeError("Enter a name")
        seeFocus(field("form-name"))
        type("Desk", into: field("form-name"))
        press(button("close"))
        press(app.buttons["Keep editing"].firstMatch)
        XCTAssertEqual(field("form-name").value as? String, "Desk")
        press(button("close"))
        press(button("discard"))
        wait("The form stays") { !self.field("form-name").exists }

        app.terminate()
        app.launchArguments = []
        app.launch()
        seeInventory()
        XCTAssertFalse(field("form-name").exists)
        XCTAssertFalse(server.targets.contains { $0.hasPrefix("POST /api/v1/g/home/drafts") })
    }

    private func openForm() {
        let scan = button("scan")
        reach(scan)
        scan.press(forDuration: 1.2)
        press(button("add-by-hand"))
        see(field("form-name"))
    }

    private func seeNotice(_ text: String) {
        let notice = app.descendants(matching: .any)["notice"].firstMatch
        wait("There is no notice “\(text)”") { notice.exists && notice.label.contains(text) }
    }
}
