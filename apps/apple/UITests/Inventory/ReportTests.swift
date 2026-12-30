import XCTest

final class ReportTests: AppTestCase {
    func testExpiringWarrantiesOpenTheFilteredItemList() throws {
        try openExpiringWarranties(largeText: false)
    }

    func testWarrantyFiguresBecomeRowsAtTheLargestTextSize() throws {
        try openExpiringWarranties(largeText: true)
    }

    private func openExpiringWarranties(largeText: Bool) throws {
        let server = try startServer()
        let size = ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"]
        launch(on: server.address, largeText ? size : [])
        #if targetEnvironment(simulator)
        let checkShortcut = largeText && UIDevice.current.userInterfaceIdiom == .pad
        // XCTest can drop the first key even when it reports that the old app has stopped.
        // Send Escape on the root list before navigating. Never retry Command-F.
        if checkShortcut {
            reach(button("account"))
            app.typeKey(XCUIKeyboardKey.escape.rawValue, modifierFlags: [])
            reach(button("account"))
        }
        #endif
        openSettings()
        scroll(to: button("reports"))
        press(button("reports"))
        let figure = button("report-expiring")
        scroll(to: figure)
        reach(figure)
        XCTAssertTrue(figure.label.contains("Warranty expiring"), figure.label)
        XCTAssertTrue(figure.label.contains(where: { $0.isNumber }), figure.label)
        if largeText { XCTAssertGreaterThan(figure.frame.width, app.frame.width / 2) }
        keepPicture(largeText ? "R02-reports-large-text" : "R01-reports")
        press(figure)
        see(search)
        wait("The warranty filter did not reach the list") {
            server.targets.contains { $0.contains("/commodities?") && $0.contains("warranty_status=expiring") }
        }
        #if targetEnvironment(simulator)
        // The Items root is still in the stack. Its search field must not take the shortcut.
        if checkShortcut {
            reach(search)
            app.typeKey("f", modifierFlags: .command)
            seeFocus(search)
        }
        #endif
    }

    func testALabelIsRebuiltWhenTheSheetChanges() throws {
        let server = try startServer()
        launch(on: server.address)
        openItem("Bicycle")
        choose("Print label")
        preview("single-0")
        XCTAssertEqual(button("sheet-single").label, "One per page")
        XCTAssertEqual(button("sheet-a4").label, "A4, 21 labels")
        XCTAssertEqual(button("sheet-letter").label, "Letter, 30 labels")
        press(button("sheet-a4"))
        checkA4Preview()
        keepPicture("R03-labels")
        rotatePreview(checkA4Preview)
        keepPicture("R05-labels-after-rotation")
    }

    private func rotatePreview(_ check: () -> Void) {
        XCUIDevice.shared.orientation = .landscapeLeft
        wait("The preview did not rotate") { self.app.frame.width > self.app.frame.height }
        check()
        // Let iPadOS finish the rotation before XCTest replaces this app for the next test.
        XCUIDevice.shared.orientation = .portrait
        wait("The preview did not return to portrait") { self.app.frame.height > self.app.frame.width }
        check()
    }

    private func checkA4Preview() {
        preview("a4-0")
        XCTAssertEqual(button("sheet-skip").label, "Skip labels: 0")
        let sheet = button("sheet-a4")
        let strip = app.scrollViews["label-sheets"].firstMatch
        see(strip)
        wait("The selected sheet is outside the visible options") {
            let frame = sheet.frame
            let viewport = strip.frame
            return sheet.isSelected && frame.width > 0 && viewport.width > 0
                && frame.intersection(viewport).width >= min(frame.width, viewport.width) - 1
        }
    }

    func testInsurancePhotosAreResizedForPrinting() throws {
        let server = try startServer()
        launch(on: server.address)
        openItem("Bicycle")
        choose("Printable report")
        preview("report")
        keepPicture("R04-insurance")
        let photos = app.descendants(matching: .any)["report-large-photos"].firstMatch
        XCTAssertEqual(photos.label, "Large photos")
        press(photos)
        preview("large")
        rotatePreview { self.preview("large") }
        keepPicture("R06-insurance-after-rotation")
    }

    private func preview(_ edition: String, file: StaticString = #filePath, line: UInt = #line) {
        let page = app.descendants(matching: .any)["preview-\(edition)"].firstMatch
        see(page, file: file, line: line)
        let name = edition == "report" || edition == "large" ? "Insurance report" : "Labels"
        XCTAssertEqual(page.label, name, file: file, line: line)
        XCTAssertTrue((page.value as? String ?? "").isEmpty, file: file, line: line)
        reach(button("paper-print"), file: file, line: line)
        reach(button("paper-share"), file: file, line: line)
        XCTAssertEqual(button("paper-print").label, "Print", file: file, line: line)
        XCTAssertEqual(button("paper-share").label, "Share", file: file, line: line)
    }
}
