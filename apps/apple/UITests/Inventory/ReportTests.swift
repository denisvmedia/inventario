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
        openSettings()
        scroll(to: button("reports"))
        press(button("reports"))
        let figure = button("report-expiring")
        scroll(to: figure)
        reach(figure)
        if largeText { XCTAssertGreaterThan(figure.frame.width, app.frame.width / 2) }
        keepPicture(largeText ? "R02-reports-large-text" : "R01-reports")
        press(figure)
        see(search)
        wait("The warranty filter did not reach the list") {
            server.targets.contains { $0.contains("/commodities?") && $0.contains("warranty_status=expiring") }
        }
    }

    func testALabelIsRebuiltWhenTheSheetChanges() throws {
        let server = try startServer()
        launch(on: server.address)
        openItem("Bicycle")
        choose("Print label")
        preview("single-0")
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
        press(app.descendants(matching: .any)["report-large-photos"].firstMatch)
        preview("large")
        rotatePreview { self.preview("large") }
        keepPicture("R06-insurance-after-rotation")
    }

    private func preview(_ edition: String, file: StaticString = #filePath, line: UInt = #line) {
        see(app.descendants(matching: .any)["preview-\(edition)"].firstMatch, file: file, line: line)
        reach(button("paper-print"), file: file, line: line)
        reach(button("paper-share"), file: file, line: line)
    }
}
