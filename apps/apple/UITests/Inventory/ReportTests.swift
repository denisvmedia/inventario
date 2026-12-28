import XCTest

final class ReportTests: AppTestCase {
    func testExpiringWarrantiesOpenTheFilteredItemList() throws {
        let server = try startServer()
        launch(on: server.address)
        openSettings()
        scroll(to: button("reports"))
        press(button("reports"))
        see(button("report-expiring"))
        keepPicture("R01-reports")
        press(button("report-expiring"))
        see(search)
        wait("The warranty filter did not reach the list") {
            server.targets.contains { $0.contains("/commodities?") && $0.contains("warranty_status=expiring") }
        }
    }

    func testWarrantyFiguresBecomeRowsAtTheLargestTextSize() throws {
        let server = try startServer()
        launch(on: server.address, ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"])
        openSettings()
        scroll(to: button("reports"))
        press(button("reports"))
        let figure = button("report-expiring")
        scroll(to: figure)
        reach(figure)
        XCTAssertGreaterThan(figure.frame.width, app.frame.width / 2)
        keepPicture("R02-reports-large-text")
    }

    func testALabelIsRebuiltWhenTheSheetChanges() throws {
        let server = try startServer()
        launch(on: server.address)
        openItem("Bicycle")
        choose("Print label")
        preview("single-0")
        press(button("sheet-a4"))
        preview("a4-0")
        keepPicture("R03-labels")
        XCUIDevice.shared.orientation = .landscapeLeft
        preview("a4-0")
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
    }

    private func preview(_ edition: String, file: StaticString = #filePath, line: UInt = #line) {
        see(app.descendants(matching: .any)["preview-\(edition)"].firstMatch, file: file, line: line)
        reach(button("paper-print"), file: file, line: line)
        reach(button("paper-share"), file: file, line: line)
    }
}
