import XCTest

/// Loans, service and reminders as a person uses them, on the page of an item and in the Activity tab.
final class CareTests: AppTestCase {
    private var server: StubServer!

    override func setUpWithError() throws {
        try super.setUpWithError()
        server = try startServer()
    }

    func testAnItemIsLentAndComesBack() {
        launch(on: server.address)
        openItem("Guitar")
        press(button("add-loans"))
        let save = button("main-action")
        see(save)
        XCTAssertFalse(save.isEnabled)
        type("Anna", into: field("care-name"))
        press(save)

        // An item that is away can neither be lent nor go to service.
        let loan = button("care-loans")
        wait("The loan is not on the page") { loan.exists && loan.label.contains("Lent to Anna") }
        wait("The item can be lent again") { !self.button("add-loans").exists && !self.button("add-services").exists }

        // The form of the loan has what the server knows now.
        press(loan)
        wait("The form has another name") { self.field("care-name").value as? String == "Anna" }
        type(" B.", into: field("care-name"))
        press(save)
        wait("The loan keeps its old name") { loan.label.contains("Anna B.") }

        press(button("finish-loans"))
        see(app.descendants(matching: .any)["finish-record"].firstMatch)
        press(save)
        wait("The loan stays on the page") { !loan.exists }
        see(button("add-loans"))
        XCTAssertEqual(
            server.targets.filter { !$0.hasPrefix("GET") && $0.contains("/loans") }.map { $0.prefix { $0 != " " } },
            ["POST", "PATCH", "POST"]
        )
    }

    func testWhatIsLateIsDoneInTheActivityTab() {
        launch(on: server.address)
        openActivity()
        // The oldest day comes first.
        let entries = app.buttons.matching(identifier: "activity-entry")
        wait("The late loan is not at the top") {
            entries.firstMatch.exists && entries.firstMatch.label.hasPrefix("Drill, Lent to A neighbor, Overdue")
        }
        press(button("finish-loans"))
        press(button("main-action"))
        wait("The loan stays in the list") { !self.entry("Drill").exists }

        // The filter says what the list shows.
        press(button("part-loans"))
        see(entry("Headphones"))
        XCTAssertFalse(entry("Drill").exists)
        chooseFilter("Returned")
        see(entry("Drill"))
        XCTAssertFalse(button("finish-loans").exists)

        // A new record begins with its item. One that is away already gets no form.
        press(button("add-activity"))
        pick("Bicycle")
        see(app.descendants(matching: .any)["pieces"].firstMatch)
        press(button("close"))
        wait("The sheet stays") { !self.button("close").exists }
        press(button("add-activity"))
        pick("Headphones")
        see(app.descendants(matching: .any)["absence"].firstMatch)
        press(button("close"))
        wait("The sheet stays") { !self.button("close").exists }
        press(button("add-activity"))
        pick("Guitar")
        type("Boris", into: field("care-name"))
        press(button("main-action"))
        chooseFilter("Open")
        press(entry("Guitar"))
        wait("The item does not open") { self.app.staticTexts["item-name"].firstMatch.label == "Guitar" }
    }

    func testAViewerFindsNothingThatChangesARecord() {
        launch(on: server.address, with: StubInventario.passwordOfViewer)
        openActivity()
        see(entry("Drill"))
        XCTAssertFalse(button("finish-loans").exists)
        XCTAssertFalse(button("add-activity").exists)

        press(entry("Drill"))
        let loan = app.descendants(matching: .any)["care-loans"].firstMatch
        see(loan)
        XCTAssertFalse(app.buttons["care-loans"].exists)
        for id in ["add-reminders", "finish-loans", "edit-reminders"] { XCTAssertFalse(button(id).exists, id) }
    }

    // MARK: - Steps

    private func openActivity() {
        see(item("Armchair"))
        wait("Activity does not open") {
            self.savePasswordLater()
            if self.tab("Activity").isHittable { self.tab("Activity").tap() }
            return self.button("part-upcoming").waitForExistence(timeout: 5)
        }
    }

    private func entry(_ name: String) -> XCUIElement {
        app.buttons.matching(identifier: "activity-entry")
            .matching(NSPredicate(format: "label BEGINSWITH %@", name)).firstMatch
    }

    /// The button of a loan has the same word as a filter.
    private func chooseFilter(_ name: String) {
        press(button("activity-filter"))
        let entry = NSPredicate(format: "label == %@ AND NOT identifier BEGINSWITH 'finish-'", name)
        press(app.buttons.matching(entry).firstMatch)
        wait("The filter is not \(name)") { self.button("activity-filter").label.contains(name) }
    }

    /// The sheet of an iPad has room for fewer rows than an iPhone.
    private func pick(_ name: String) {
        let rows = app.buttons.matching(identifier: "pick-item")
        see(rows.firstMatch)
        let row = rows.matching(NSPredicate(format: "label BEGINSWITH %@", name)).firstMatch
        let list = app.collectionViews.containing(.button, identifier: "pick-item").firstMatch
        for _ in 0..<4 where !row.exists || !row.isHittable { list.swipeUp(velocity: .slow) }
        press(row)
    }
}
