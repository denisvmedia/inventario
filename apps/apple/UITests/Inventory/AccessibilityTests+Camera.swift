import XCTest

extension AccessibilityTests {
    func testLandscapeCamera() throws {
        try requireAudit()
        try XCTSkipUnless(UIDevice.current.userInterfaceIdiom == .phone, "Checks a short phone window.")
        let server = try startServer()
        for language in ["cs", "ru"] {
            XCUIDevice.shared.orientation = .portrait
            launch(on: server.address, ["-inventario-sample-camera", "on", "-AppleLanguages", "(\(language))"])
            wait("The camera needs a portrait launch") { self.app.frame.width < self.app.frame.height }
            waitForTab(button("scan"))
            press(button("scan"))
            see(button("shutter"))
            turnToLandscape()
            for key in ["close", "light", "shutter", "pick-photo", "pick-document"] { checkControl(key) }
            checkFrame(app.descendants(matching: .any)["camera-mode"].firstMatch)
            press(button("shutter"))
            for key in ["remove-file", "use-photos", "shutter"] { checkControl(key) }
            XCTAssertEqual(button("remove-file").label, language == "cs" ? "Odebrat fotku 1" : "Убрать фото 1")
            keepPicture("G10-camera-landscape-\(language)")
            // On iOS 26 rotating the previous camera session can leave the next launch black.
            app.terminate()
        }
    }
}
