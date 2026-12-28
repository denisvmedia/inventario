import Vision
import XCTest

final class LockTests: AppTestCase {
    // The app reconnects to the same server after a restart.
    private var server: StubServer!

    private func openInventory() throws {
        server = try startServer()
        launch(on: server.address)
        seeInventory()
    }

    private func restart(_ arguments: String...) {
        app.terminate()
        app.launchArguments = arguments
        app.launch()
    }

    /// What a person can read on the whole screen, also outside of the app.
    private func textsOnScreen() throws -> [String] {
        let request = VNRecognizeTextRequest()
        let picture = try XCTUnwrap(XCUIScreen.main.screenshot().image.cgImage)
        try VNImageRequestHandler(cgImage: picture).perform([request])
        return (request.results ?? []).compactMap { $0.topCandidates(1).first?.string }
    }

    private func openAppSwitcher() {
        let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        let edge = springboard.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.999))
        let middle = springboard.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        edge.press(forDuration: 0.1, thenDragTo: middle, withVelocity: .slow, thenHoldForDuration: 1.5)
    }

    func testThePinOpensTheAppWhereItWas() throws {
        try openInventory()
        openSettings()
        scroll(to: button("app-lock"))
        press(button("app-lock"))
        setPin()
        lockRightAway()
        press(app.navigationBars.buttons.firstMatch)
        see(button("app-lock"))
        press(app.navigationBars.buttons.firstMatch)
        openForm()
        type("Lamp", into: field("form-name"))

        XCTAssertTrue(try textsOnScreen().contains { $0.contains("Lamp") })
        openAppSwitcher()
        let texts = try textsOnScreen()
        XCTAssertFalse(texts.contains { $0.contains("Lamp") || $0.contains("item") }, "\(texts)")
        app.activate()
        leaveAndComeBack()

        see(lockScreen)
        XCTAssertFalse(field("form-name").exists || app.keyboards.firstMatch.exists)
        enter("1379")
        see("Wrong PIN")
        keepPicture("L01-locked")
        XCTAssertTrue(lockScreen.exists)
        enter(Self.pin)
        seeNoLock()
        // The field still has its text and the keyboard.
        seeFocus(field("form-name"))
        app.typeText("shade")
        wait("The text is gone") { self.field("form-name").value as? String == "Lampshade" }

        restart()
        see(lockScreen)
        XCTAssertFalse(button("account").exists || field("form-name").exists)
        // A hardware keyboard.
        typeKeys(Self.pin)
        seeNoLock()
        wait("The form does not come back") { self.field("form-name").value as? String == "Lampshade" }
    }

    func testAForgottenPinCostsTheSession() throws {
        try openInventory()
        restart("-inventario-pin", Self.pin)
        see(lockScreen)
        for _ in 0..<5 { typeKeys("1379") }
        see(message(beginsWith: "Too many attempts."))
        restart()

        see(lockScreen)
        // On a slow simulator the wait can be over by now. Then this is the sixth wrong PIN, which begins another one.
        typeKeys("1379")
        see(message(beginsWith: "Too many attempts."))
        // The right PIN has to wait, too.
        XCTAssertFalse(button("digit-2").isEnabled)
        typeKeys(Self.pin)
        XCTAssertTrue(lockScreen.exists)
        press(button("forgot-pin"))
        press(button("confirm-forgot"))

        see(field("email"))
        XCTAssertFalse(lockScreen.exists)
        restart()
        see(field("email"))
        XCTAssertFalse(lockScreen.exists)
    }

    private func message(beginsWith text: String) -> XCUIElement {
        app.staticTexts.matching(identifier: "pin-message")
            .matching(NSPredicate(format: "label BEGINSWITH %@", text)).firstMatch
    }
}
