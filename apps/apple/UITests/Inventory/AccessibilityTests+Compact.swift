import XCTest

extension AccessibilityTests {
    /// At the largest text size on iPhone SE the Tags chip, a location total
    /// and the empty Inbox title used to end in an ellipsis.
    func testCompactTranslations() throws {
        try requireAudit()
        try XCTSkipUnless(
            UIDevice.current.userInterfaceIdiom == .phone && auditSize == "accessibility-extra-extra-extra-large",
            "Checks the largest text on a phone."
        )
        let server = try startServer()
        for language in ["cs", "ru"] {
            let czech = language == "cs"
            launch(on: server.address, ["-AppleLanguages", "(\(language))"])
            waitForTab(button("filters"))

            press(tab(czech ? "Místa" : "Места"))
            let location = button("location")
            wait("The location total did not load") { location.exists && location.label.contains("125") }
            try checkTranslation("places-\(language)", location)

            press(tab(czech ? "Soubory" : "Файлы"))
            try checkTranslation("files-\(language)", button("filter-tags"))

            press(tab(czech ? "Doručené" : "Входящие"))
            let title = czech ? "Doručené jsou prázdné" : "Во входящих ничего нет"
            try checkTranslation("inbox-\(language)", app.staticTexts[title].firstMatch)
            app.terminate()
        }
    }

    private func checkTranslation(_ scene: String, _ element: XCUIElement) throws {
        waitForTab(element)
        keepPicture("compact-\(scene)")
        try app.performAccessibilityAudit(for: [.textClipped, .sufficientElementDescription])
    }
}
