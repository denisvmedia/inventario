import Synchronization
import XCTest

final class OrganizeTests: AppTestCase {
    private var server: StubServer!

    // A fast swipe can carry a row from behind the tab bar past the navigation bar in one gesture.
    private func openSection(_ name: String, file: StaticString = #filePath, line: UInt = #line) {
        let row = button(name)
        for _ in 0..<6 where !row.exists || !row.isHittable {
            if !savePasswordLater() { app.swipeUp(velocity: .slow) }
        }
        press(row, file: file, line: line)
    }

    func testAddingEditingAndDeletingASeller() throws {
        server = try finish { try await StubInventario.start(respond: KeptEntry("sellers").reply) }
        launch(on: server.address)
        openSettings()
        openSection("sellers")
        press(button("organize-add"))
        type("Books", into: field("entry-name"))
        press(button("main-action"))
        let row = button("entry-kept")
        see(row)
        XCTAssertTrue(row.label.contains("Books"))
        press(row)
        replaceText(of: field("entry-name"), with: "Bookshop")
        press(button("main-action"))
        wait("The old name remains") { row.exists && row.label.contains("Bookshop") }
        keepPicture("O01-sellers")
        press(row)
        scroll(to: button("delete-entry"))
        press(button("delete-entry"))
        press(button("confirm-delete"))
        wait("The deleted seller remains") { !row.exists && self.button("organize-add").exists }
        XCTAssertTrue(server.targets.contains("DELETE /api/v1/g/home/sellers/kept"))
    }

    func testSavingAndOpeningAFilteredList() throws {
        server = try finish { try await StubInventario.start(respond: KeptEntry("saved-views").reply) }
        launch(on: server.address)
        press(button("filter-lent"))
        press(button("views"))
        press(app.buttons["Save as a view"].firstMatch)
        type("On loan", into: field("entry-name"))
        press(button("main-action"))
        wait("The view was not saved") {
            !self.button("main-action").exists && self.button("views").label.contains("On loan")
        }
        press(button("reset-filters"))
        see(item("Armchair"))
        press(button("views"))
        press(app.buttons["Manage views"].firstMatch)
        see(button("entry-kept"))
        see(button("edit-kept"))
        keepPicture("O02-views")
        press(button("entry-kept"))
        see(item("Drill"))
        XCTAssertFalse(item("Armchair").exists)
    }

    func testItemAndFileTagsAreSeparate() throws {
        server = try startServer()
        launch(on: server.address)
        openSettings()
        openSection("tags")
        see(button("entry-work"))
        keepPicture("O03-item-tags")
        press(app.segmentedControls.buttons["Files"].firstMatch)
        see(button("entry-manual"))
        XCTAssertFalse(button("entry-work").exists)
        keepPicture("O04-file-tags")
    }

    func testMovingAndRenamingAChoiceKeepsItsId() throws {
        let field = KeptEntry("custom-fields", initial: """
            {"id":"kept","attributes":{"name":"Color","type":"select","options":[
                {"id":"a","label":"Red","item_count":4},{"id":"b","label":"Green"}
            ]}}
            """)
        server = try finish { try await StubInventario.start(respond: field.reply) }
        launch(on: server.address)
        openSettings()
        openSection("custom-fields")
        press(button("entry-kept"))
        press(button("choice-menu-b"))
        press(app.buttons["Move up"].firstMatch)
        replaceText(of: self.field("choice-a"), with: "Crimson")
        press(button("main-action"))
        wait("The updated field was not saved") {
            self.server.targets.contains("PATCH /api/v1/g/home/custom-fields/kept") && self.button("entry-kept").exists
        }
        press(button("entry-kept"))
        let green = self.field("choice-b")
        let crimson = self.field("choice-a")
        see(green)
        see(crimson)
        XCTAssertLessThan(green.frame.minY, crimson.frame.minY)
        XCTAssertEqual(green.value as? String, "Green")
        XCTAssertEqual(crimson.value as? String, "Crimson")
    }

    func testTypeSymbolsAndTemplates() throws {
        server = try startServer()
        launch(on: server.address)
        openSettings()
        openSection("item-types")
        press(button("entry-electronics"))
        press(button("symbol-camera"))
        XCTAssertTrue(button("symbol-camera").isSelected)
        keepPicture("O05-type-symbols")
        press(button("cancel"))
        goBack()
        openSection("custom-fields")
        press(button("organize-add"))
        type("Warranty code", into: field("entry-name"))
        let electronics = app.switches["template-electronics"].firstMatch
        scroll(to: electronics)
        reach(electronics)
        electronics.coordinate(withNormalizedOffset: CGVector(dx: 0.95, dy: 0.5)).tap()
        let value = field("default-electronics")
        scroll(to: value)
        reach(value)
        keepPicture("O06-field-template")
    }

    func testAViewerCanShowTheItemsButCannotEdit() throws {
        server = try startServer()
        launch(on: server.address, with: StubInventario.passwordOfViewer)
        openSettings()
        openSection("saved-views")
        see(button("entry-0"))
        XCTAssertFalse(button("entry-1").isEnabled)
        XCTAssertFalse(button("organize-add").exists)
        press(button("entry-0"))
        see(item("Laptop"))
        XCTAssertFalse(item("Armchair").exists)
    }
}

/// Keeps one seller, custom field or saved view. The list returns exactly what the form sent.
private final class KeptEntry: Sendable {
    private let path: String
    private let row = Mutex<String?>(nil)

    init(_ list: String, initial: String? = nil) {
        path = "/api/v1/g/home/\(list)"
        row.withLock { $0 = initial }
    }

    func reply(_ request: StubServer.Request) -> Reply? {
        switch (request.method, request.target) {
        case ("GET", path):
            return .json(#"{"data":[\#(row.withLock { $0 } ?? "")]}"#)
        case ("DELETE", path + "/kept"):
            row.withLock { $0 = nil }
            return .status(204)
        case ("POST", path), ("PATCH", path + "/kept"):
            guard let body = try? JSONSerialization.jsonObject(with: request.body) as? [String: Any],
                  var data = body["data"] as? [String: Any] else { return .status(400) }
            data["id"] = "kept"
            if path.hasSuffix("/saved-views"), var attributes = data["attributes"] as? [String: Any] {
                attributes["can_edit"] = true
                attributes["can_delete"] = true
                data["attributes"] = attributes
            }
            guard let bytes = try? JSONSerialization.data(withJSONObject: data) else { return .status(400) }
            guard let saved = String(data: bytes, encoding: .utf8) else { return .status(400) }
            row.withLock { $0 = saved }
            return .json(#"{"data":\#(saved)}"#)
        default: return nil
        }
    }
}
