import XCTest

/// What a person does with the lock of the app.
extension AppTestCase {
    static var pin: String { "2580" }

    var lockScreen: XCUIElement { app.otherElements["lock-screen"].firstMatch }

    /// Taps the digits on the pad.
    func enter(_ pin: String, file: StaticString = #filePath, line: UInt = #line) {
        for digit in pin { press(button("digit-\(digit)"), file: file, line: line) }
    }

    /// Types the digits on a hardware keyboard, which is much quicker. `typeText` wants a text field. XCTest does not
    /// bring Delete and Return to a view that is none.
    func typeKeys(_ digits: String) {
        for digit in digits { app.typeKey(String(digit), modifierFlags: []) }
    }

    /// Sets a PIN on the page of the lock, which is open.
    func setPin() {
        press(button("main-action"))
        see("Choose a PIN")
        typeKeys(Self.pin)
        press(button("main-action"))
        see("Repeat the PIN")
        typeKeys(Self.pin)
        // After confirmation the list starts at the top. At large sizes the introductory
        // text fills a page and the change button is not in the view hierarchy yet.
        if !button("change-pin").waitForExistence(timeout: 2) {
            scroll(to: button("change-pin"))
        }
        see(button("change-pin"))
    }

    /// Lets the app ask for the PIN as soon as it comes back.
    func lockRightAway() {
        press(app.buttons["lock-after"].firstMatch)
        press(app.buttons["Right away"].firstMatch)
        wait("The choice does not stay") { self.app.buttons["lock-after"].firstMatch.label.contains("Right away") }
    }

    func leaveAndComeBack() {
        XCUIDevice.shared.press(.home)
        wait("The app stays in front") { self.app.state != .runningForeground }
        app.activate()
    }

    func seeNoLock(file: StaticString = #filePath, line: UInt = #line) {
        wait("The lock stays", file: file, line: line) { !self.lockScreen.exists }
    }
}
