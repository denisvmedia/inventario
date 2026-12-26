import XCTest

final class UploadScenarioTests: ScenarioTestCase {
    /// The photos of the other scenarios go to the other server, because this one must not get any.
    override var server: String { quietServer }

    // parity:S13
    func testS13AnotherServerGetsNothingOfTheFirstOne() throws {
        let twin = try finish { [server] in try await WebStep.s13(server) }
        let first = try finish { try await StubInventario.startTwin(slug: twin.slug, bicycle: twin.bicycle) }
        launch("-inventario-sample-photo")
        connect(to: first.address)
        signIn()
        openItem("Bicycle")
        press(button("add-photo"))
        press(app.buttons["Choose a photo"].firstMatch)
        let upload = "POST /api/v1/g/\(twin.slug)/uploads/file"
        wait("The photo does not leave") { first.targets.contains(upload) }
        see(app.descendants(matching: .any)["uploads"].firstMatch)
        keepPicture("S13-first-server")

        goBackToTheItems()
        press(button("account"))
        press(button("change-server"))
        replaceText(of: field("address"), with: server)
        press(button("main-action"))
        press(app.alerts.buttons["Change server"])
        seeFocus(field("email"))
        XCTAssertFalse(notice.exists, "The files of the first server do not wait for this one")
        let count = first.requests.count

        signIn(as: Seed.owner, with: Seed.password)
        // The first server has a guitar, and this one has none.
        see(item("Camera Lens"))
        XCTAssertFalse(item("Guitar").exists)
        type("Bicycle\n", into: search)
        openItem("Bicycle")
        XCTAssertFalse(app.descendants(matching: .any)["uploads"].firstMatch.exists)
        for tile in tiles { XCTAssertNotEqual(tile.label, "Sample photo.jpeg") }
        keepPicture("S13-second-server")

        app.terminate()
        app.launchArguments = []
        app.launch()
        // The page of the item opens again on an iPhone, and the list with it on an iPad.
        wait("No inventory opens") { self.app.staticTexts["item-name"].firstMatch.exists || self.search.exists }
        XCTAssertFalse(field("email").exists)
        XCTAssertFalse(app.descendants(matching: .any)["uploads"].firstMatch.exists)
        XCTAssertEqual(first.requests.count, count, "The first server gets nothing more")
        XCTAssertEqual(first.targets.filter { $0 == upload }.count, 1)
        keepPicture("S13-restarted")
    }

    private var tiles: [XCUIElement] {
        app.descendants(matching: .any).matching(identifier: "photo-tile").allElementsBoundByIndex
    }

    private var notice: XCUIElement { app.descendants(matching: .any)["notice"].firstMatch }

    /// An iPad has the button of the account next to the item.
    private func goBackToTheItems() {
        for _ in 0..<3 where !button("account").exists || !button("account").isHittable {
            app.navigationBars.buttons.firstMatch.tap()
            RunLoop.current.run(until: Date(timeIntervalSinceNow: 1))
        }
    }
}
