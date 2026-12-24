import XCTest

final class LaunchTests: XCTestCase {
    @MainActor
    func testShowsTheNameOfTheApp() {
        let app = XCUIApplication()
        app.launch()

        XCTAssertTrue(app.staticTexts["Inventario Admin"].waitForExistence(timeout: 30))
    }
}
