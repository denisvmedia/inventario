import XCTest

/// The form with a real server.
final class FormScenarioTests: ScenarioTestCase {
    /// A name that no other run has.
    private func newName() -> String { "Cordless \(WebStep.drill) \(UUID().uuidString.prefix(8))" }

    // parity:S03
    func testS03ANameSurvivesARestart() {
        let name = newName()
        start()
        openForm()
        type(name, into: field("form-name"))
        keepPicture("S03-form")

        // Nothing tells the app that it is about to end.
        app.terminate()
        app.launchArguments = []
        app.launch()
        wait("The name is gone") { self.field("form-name").value as? String == name }
        press(button("main-action"))

        seeItem(name)
        keepPicture("S03-item")
    }

    // parity:S04
    func testS04APhotoOfTheLibraryIsOnTheNewItem() {
        let name = newName()
        start("-inventario-sample-photo")
        openForm()
        type(name, into: field("form-name"))
        press(button("add-files"))
        press(app.buttons["Choose a photo"].firstMatch)
        see(app.descendants(matching: .any)["form-file"].firstMatch)
        XCTAssertEqual(field("form-name").value as? String, name)
        keepPicture("S04-form")
        press(button("main-action"))

        seeItem(name)
        see(app.descendants(matching: .any)["photos"].firstMatch)
        keepPicture("S04-item")
    }

    /// The server clears what is missing in the record that the app sends.
    func testAnEditKeepsEveryOtherField() throws {
        let before = try finish { [server] in try await WebStep.fill("Kettle", on: server) }
        start()
        type("Kettle\n", into: search)
        openItem("Kettle")
        press(button("edit-item"))
        see(field("form-name"))
        // The way through the fields with Return only.
        type("\n", into: field("form-name"))
        seeFocus(field("form-quantity"))
        press(button("next-field"))
        seeFocus(field("form-brand"))
        replaceText(of: field("form-brand"), with: "Southwind")
        press(button("main-action"))
        wait("The form stays") { !self.field("form-brand").exists }
        see(app.staticTexts["item-name"].firstMatch)

        let after = try finish { [server] in try await WebStep.record("Kettle", on: server) }

        let changed = Set(before.keys).union(after.keys).filter { before[$0] != after[$0] }
        XCTAssertEqual(changed, ["brand", "revision"])
    }

    private func start(_ arguments: String...) {
        app.launchArguments = ["-inventario-reset"] + arguments
        app.launch()
        connect(to: server)
        signIn(as: Seed.owner, with: Seed.password)
        see(search)
    }

    private func openForm() {
        let scan = button("scan")
        reach(scan)
        scan.press(forDuration: 1.2)
        press(button("add-by-hand"))
        see(field("form-name"))
    }

    private func seeItem(_ name: String) {
        wait("The page of the item does not open") { self.app.staticTexts["item-name"].firstMatch.exists }
        XCTAssertEqual(app.staticTexts["item-name"].firstMatch.label, name)
        XCTAssertFalse(field("form-name").exists)
    }
}
