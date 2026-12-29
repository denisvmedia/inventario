import XCTest

/// The item list as a person uses it: the head of the page while the list moves, the filters, and who may do what.
final class ItemListScenes: AppTestCase {
    private var server: StubServer!

    override func setUpWithError() throws {
        try super.setUpWithError()
        server = try startServer()
    }

    func testTheHeadStaysWhileTheItemsScroll() {
        launch(on: server.address)
        see(item("Armchair"))
        let (lent, search) = (button("filter-lent"), search)
        see(lent)

        // Without a filter only the field and the buttons stay. On an iPhone they are in one row.
        scrollDown(until: "Box 20")
        XCTAssertFalse(isInSight(lent))
        XCTAssertTrue(isInSight(search))
        // An iPad on its short side has the tabs there.
        if UIDevice.current.userInterfaceIdiom == .phone {
            XCTAssertEqual(search.frame.midY, button("filters").frame.midY, accuracy: 6)
            XCTAssertEqual(search.frame.midY, button("account").frame.midY, accuracy: 6)
        }
        checkReach()

        // A search that starts here shows its first result under the field.
        type("box", into: search)
        wait("The results do not begin at the top") {
            self.isInSight(self.item("Box 14")) && self.item("Box 14").frame.minY < search.frame.maxY + 120
        }
        search.typeText("\n")
        press(app.buttons["Clear search"].firstMatch)
        see(item("Armchair"))
        // A tap of VoiceOver goes to the middle of a frame.
        XCTAssertFalse(button("filters").frame.intersects(button("account").frame))

        // With a filter its chip and Reset stay, too.
        press(button("filters"))
        // A row has a switch in a switch, and only the inner one takes a tap.
        let noPhoto = app.switches["no_photo"].switches.firstMatch
        let apply = button("apply")
        // On iPadOS 26, a switch below a floating sheet can report itself hittable.
        // Tapping there closes the sheet. Bring the entire switch above the footer first.
        func visible() -> Bool {
            guard noPhoto.exists, noPhoto.isHittable, apply.exists else { return false }
            let frame = noPhoto.frame
            return frame.minY > button("close").frame.maxY && frame.maxY < apply.frame.minY
        }
        for _ in 0..<8 where !visible() { scrollFilters() }
        guard visible() else { return XCTFail("The missing-photo filter is outside the visible sheet") }
        press(noPhoto)
        press(apply)
        let chip = button("filter-no_photo")
        see(chip)
        scrollDown(until: "Box 30")
        XCTAssertTrue(isInSight(chip) && isInSight(button("reset-filters")))
        XCTAssertGreaterThan(chip.frame.minY, search.frame.maxY)

        // A tap on the open tab clears the list, which begins at its top then. When the bar is small, it only grows at
        // the first tap.
        press(tab("Items"))
        if !chip.waitForNonExistence(timeout: 2) { press(tab("Items")) }
        wait("The filter stays") { !chip.exists }
        wait("The list is not at its top") { self.isInSight(self.item("Armchair")) }
    }

    func testAPersonWhoMayOnlyLook() {
        launch(on: server.address, with: StubInventario.passwordOfViewer)
        checkActions(canWrite: false)
        checkPlaces(canWrite: false)
    }

    func testTheArchiveAndTheViewsOfAList() {
        launch(on: server.address)
        checkActions(canWrite: true)

        press(button("views"))
        XCTAssertFalse(app.buttons["Of the old seller"].firstMatch.isEnabled)
        press(app.buttons["Work things"].firstMatch)
        see(button("filter-tag-work"))
        wait("The view shows something else") { self.item("Laptop").exists && !self.item("Armchair").exists }

        press(button("filters"))
        press(button("open-archive"))
        // The archive of a view has what the view asks for.
        see(item("Old phone"))
        XCTAssertFalse(item("Laptop").exists || item("Umbrella").exists)
        XCTAssertFalse(button("scan").exists)
        // Only the row of filters is between the field and the first item.
        wait("A gap is above the items") {
            0..<80 ~= self.item("Old phone").frame.minY - self.search.frame.maxY
        }

        // The list is as it was below the archive.
        app.navigationBars.buttons.firstMatch.tap()
        see(button("filter-tag-work"))
        see(item("Laptop"))
    }

    // MARK: - The hands

    /// The same steps for a person who can write and for one who may only look, so a name that is wrong here fails for
    /// the first one.
    private func checkActions(canWrite: Bool, file: StaticString = #filePath, line: UInt = #line) {
        let armchair = item("Armchair")
        reach(armchair, file: file, line: line)
        XCTAssertEqual(button("scan").exists, canWrite, file: file, line: line)

        armchair.press(forDuration: 1)
        let open = app.buttons["Open"].firstMatch
        see(open, file: file, line: line)
        for name in ["Change status", "Move to an area", "Select several", "Move to Trash"] {
            XCTAssertEqual(app.buttons[name].exists, canWrite, name, file: file, line: line)
        }
        // The menu goes away at a tap next to it.
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.9)).tap()
        wait("The menu stays", file: file, line: line) { !open.exists }

        // The cards of an iPad have no swipe.
        guard UIDevice.current.userInterfaceIdiom == .phone else { return }
        reach(armchair, file: file, line: line)
        armchair.swipeLeft()
        let trash = app.buttons["Move to Trash"].firstMatch
        XCTAssertEqual(trash.waitForExistence(timeout: canWrite ? 10 : 1), canWrite, file: file, line: line)
        if canWrite { armchair.swipeRight() }
    }

    /// VoiceOver finds the field and the buttons over the items, and each item that is in sight below them.
    private func checkReach() {
        for element in [search, button("filters"), button("account"), button("scan")] { reach(element) }
        let head = search.frame.maxY
        let items = app.buttons.matching(identifier: "item").allElementsBoundByIndex.prefix(12)
        let first = items.first { $0.frame.midY > head + 12 }
        XCTAssertEqual(first?.isHittable, true, first?.label ?? "No item is in sight")
    }

    /// Whether the middle of the element is in the window.
    private func isInSight(_ element: XCUIElement) -> Bool {
        guard element.exists else { return false }
        let frame = element.frame
        return frame.minY > 0 && app.frame.contains(CGPoint(x: frame.midX, y: frame.midY))
    }

    /// The sheet is only a part of the window, and a small one grows before its rows move.
    private func scrollFilters() {
        let start = button("apply").coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0))
            .withOffset(CGVector(dx: 0, dy: -40))
        // The drag ends without speed. After a shorter one, the small sheet springs back instead of growing.
        start.press(forDuration: 0.05, thenDragTo: start.withOffset(CGVector(dx: 0, dy: -400)))
    }

    private func scrollDown(until name: String, file: StaticString = #filePath, line: UInt = #line) {
        var tries = 0
        while !isInSight(item(name)) {
            guard tries < 12 else { return XCTFail("\(name) does not come", file: file, line: line) }
            tries += 1
            savePasswordLater()
            app.swipeUp(velocity: .slow)
        }
    }
}
