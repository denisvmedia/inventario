import XCTest

/// The tab with all files of an inventory.
final class FilesTests: AppTestCase {
    private var world: StubInventario.World!
    /// It stops when nobody has it any more.
    private var server: StubServer!

    private func openFiles(with secret: String = StubInventario.password) throws {
        world = StubInventario.World()
        server = try finish { [world] in try await StubInventario.start(in: world!) }
        launch(on: server.address, with: secret, ["-inventario-sample-photo"])
        press(tab("Files"))
        see(file("Frame number"))
    }

    /// Finds a file by the name of its item, shows it, and filters by a kind.
    func testAPersonFindsAFile() throws {
        try openFiles()
        keepPicture("F01-files")
        let invoice = file("Invoice of the shop.pdf")
        XCTAssertTrue(invoice.label.contains("PDF"), invoice.label)
        let book = file("Service book of the bicycle, all pages in one file.pdf")
        see(book)
        XCTAssertEqual(book.label, "Service book of the bicycle, all pages in one file.pdf, PDF")
        for name in ["Bicycle in the garden", "Backup of November.xml"] {
            let named = file(name)
            if !named.exists { scroll(to: named) }
            see(named)
            XCTAssertTrue(named.label.hasPrefix(name + ", "), named.label)
        }
        press(button("filters"))
        press(app.segmentedControls.buttons["List"].firstMatch)
        press(button("apply"))
        // In the largest text size the fourth row may not be loaded yet. Wait for
        // the first row, then require that the search removes it and shows the match.
        reach(invoice)

        type("bicycle\n", into: search)
        wait("The search finds something else") { !self.file("Invoice of the shop").exists }
        let frame = file("Frame number")
        scroll(to: frame)
        press(frame)
        let title = app.descendants(matching: .any)["viewer-title"].firstMatch
        see(title)
        XCTAssertTrue(title.label.contains("Frame number"), title.label)
        app.swipeRight()
        wait("A swipe leads to no other file") { title.label.contains("Service book") }
        press(button("close-viewer"))
        // A tap on a row opens the file and selects nothing.
        reach(file("Service book"))
        XCTAssertFalse(selected.exists)

        // The line below the name leads to what the file belongs to.
        press(app.buttons["Open “Bicycle”"].firstMatch)
        wait("The item does not open") { self.app.staticTexts["item-name"].firstMatch.label == "Bicycle" }
        app.navigationBars.buttons.firstMatch.tap()

        press(tab("Files"))
        wait("The search stays") { self.file("Invoice of the shop").exists }
        press(button("kind-documents"))
        wait("The filter finds something else") { !self.file("Bicycle in the garden").exists }
        for _ in 0..<8 where !file("Paper 40").exists { app.swipeUp() }
        let paper = file("Paper 40.pdf")
        see(paper)
        XCTAssertTrue(paper.label.contains("PDF"), paper.label)
        reach(button("kind-documents"))
        XCTAssertTrue(button("kind-documents").isSelected)
        reach(search)
    }

    /// Adds a photo that belongs to nothing, gives it another title and a tag, and finds it by that tag.
    func testAPersonAddsAndChangesAFile() throws {
        try openFiles()
        press(button("upload"))
        XCTAssertFalse(app.buttons["Attach existing file"].exists)
        press(app.buttons["Choose a photo"].firstMatch)
        see(file("Sample photo"))
        XCTAssertEqual(world.files.file("Sample photo.jpeg")?.items, [])

        openMenu(of: "Sample photo", and: "Edit file")
        wait("The form does not load") { self.field("file-title").isEnabled }
        replaceText(of: field("file-title"), with: "Invoice 42")
        press(button("file-tags"))
        press(button("tag-manual"))
        press(button("close-choice"))
        press(button("main-action"))
        see(file("Invoice 42"))
        XCTAssertEqual(world.files.file("Invoice 42")?.tags, ["manual"])

        press(button("filter-tags"))
        press(button("tag-manual"))
        press(button("close-choice"))
        wait("The tag finds something else") { !self.file("Bicycle in the garden").exists }
        see(file("Invoice 42"))
        XCTAssertTrue(button("filter-tags").label.contains("Manual"), button("filter-tags").label)

        openMenu(of: "Invoice 42", and: "Scan for items")
        press(button("confirm"))
        see(app.switches.matching(NSPredicate(format: "label == %@", "Lamp")).firstMatch)
        let invoice = try XCTUnwrap(world.files.file("Invoice 42"))
        XCTAssertEqual(world.forms.reviews, [[[invoice.id]]])
    }

    func testAPersonChangesSeveralFiles() throws {
        try openFiles()
        openMenu(of: "Bicycle in the garden", and: "Select several")
        seeCount("1 selected")
        press(file("Bicycle in the garden"))
        seeCount("0 selected")
        press(file("Bicycle in the garden"))
        seeCount("1 selected")
        press(file("Invoice of the shop"))
        press(file("Service book"))
        seeCount("3 selected")
        keepPicture("F02-selection")
        XCTAssertFalse(button("upload").exists)

        // Somebody else is faster with one of them.
        world.files.delete("Invoice of the shop.pdf")
        press(button("change-tags"))
        press(button("tag-receipt"))
        press(button("apply-tags"))
        let refusal = app.descendants(matching: .any)["refusal"].firstMatch
        see(refusal)
        XCTAssertTrue(refusal.label.contains("Invoice of the shop.pdf"), refusal.label)
        press(button("close"))
        XCTAssertEqual(world.files.file("Bicycle in the garden")?.tags, ["receipt"])
        wait("The selection stays") { !self.selected.exists && self.button("upload").exists }

        openMenu(of: "Frame number", and: "Select several")
        press(file("Bicycle in the garden"))
        press(button("trash-selected"))
        press(button("confirm"))
        wait("The files stay") { !self.file("Frame number").exists && !self.file("Bicycle in the garden").exists }
        XCTAssertNil(world.files.file("Frame number"))
    }

    /// The menu has only the way to what a file belongs to, and a file that belongs to nothing has none.
    func testAPersonWhoMayOnlyLook() throws {
        try openFiles(with: StubInventario.passwordOfViewer)
        XCTAssertFalse(button("upload").exists)
        file("Frame number").press(forDuration: 1)
        see(app.buttons["Open “Bicycle”"].firstMatch)
        for name in ["Edit file", "Scan for items", "Select several", "Move to Trash", "Add to an item"] {
            XCTAssertFalse(entry(name).exists, name)
        }
        XCTAssertEqual(app.buttons.matching(identifier: "file-menu").matching(menu(of: "Bicycle in")).count, 0)
    }

    // MARK: - Steps

    /// A file in the list. The name comes first in its label.
    private func file(_ name: String) -> XCUIElement {
        app.buttons.matching(identifier: "file").matching(NSPredicate(format: "label BEGINSWITH %@", name)).firstMatch
    }

    private func menu(of name: String) -> NSPredicate { NSPredicate(format: "value BEGINSWITH %@", name) }

    private func openMenu(of name: String, and entry: String) {
        press(app.buttons.matching(identifier: "file-menu").matching(menu(of: name)).firstMatch)
        press(self.entry(entry))
    }

    /// An entry can have a second line, which is a part of its label.
    private func entry(_ name: String) -> XCUIElement {
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", name)).firstMatch
    }

    private var selected: XCUIElement { app.staticTexts["selected-count"].firstMatch }

    private func seeCount(_ text: String) {
        wait("The count is not \(text)") { self.selected.exists && self.selected.label == text }
    }
}
