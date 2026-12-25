import XCTest

/// A test that uses the app the way a person does. Elements are found by their identifiers, which are the same in every
/// language.
///
/// The tests and `setUpWithError` must not be `async`. XCTest ends the process of an asynchronous test at its first
/// failure, and such a test gets no second try. `finish` waits for asynchronous work.
@MainActor
class AppTestCase: XCTestCase {
    /// How long something may take to appear. A busy Mac is slow.
    static let patience: TimeInterval = 30

    let app = XCUIApplication()

    override func setUpWithError() throws {
        continueAfterFailure = false
        XCUIDevice.shared.orientation = .portrait
    }

    /// Starts the app as it is after its installation.
    func launch(_ arguments: String...) {
        app.launchArguments = ["-inventario-reset"] + arguments
        app.launch()
    }

    /// Waits for asynchronous work, such as the start of a server.
    func finish<Value: Sendable>(_ work: @escaping @Sendable () async throws -> Value) throws -> Value {
        let done = expectation(description: "The work is done")
        var result: Result<Value, any Error>?
        Task {
            do { result = .success(try await work()) } catch { result = .failure(error) }
            done.fulfill()
        }
        wait(for: [done], timeout: Self.patience)
        return try XCTUnwrap(result).get()
    }

    func startServer(delay: Duration = .zero) throws -> StubServer {
        try finish { try await StubInventario.start(delay: delay) }
    }

    func button(_ id: String) -> XCUIElement { app.buttons[id].firstMatch }
    func field(_ id: String) -> XCUIElement { app.textFields[id].firstMatch }
    /// A tab by its title, because SwiftUI gives the bar no identifiers at the start of the app. An iPad has the tabs
    /// in a row of plain buttons.
    func tab(_ title: String) -> XCUIElement {
        (app.tabBars.firstMatch.exists ? app.tabBars.buttons[title] : app.buttons[title]).firstMatch
    }
    var password: XCUIElement { app.secureTextFields["password"].firstMatch }
    /// The one in the form for a new account. The first one is on the page below the sheet.
    var newPassword: XCUIElement { app.secureTextFields.matching(identifier: "password").element(boundBy: 1) }
    var error: XCUIElement { app.descendants(matching: .any)["error"].firstMatch }

    func see(_ element: XCUIElement, file: StaticString = #filePath, line: UInt = #line) {
        wait("\(element) is missing", file: file, line: line) { element.exists }
    }

    func see(_ text: String, file: StaticString = #filePath, line: UInt = #line) {
        see(app.staticTexts[text].firstMatch, file: file, line: line)
    }

    /// Waits until an inventory is open. Each page with tabs has the button.
    func seeInventory(file: StaticString = #filePath, line: UInt = #line) {
        see(button("account"), file: file, line: line)
    }

    /// Waits until the element has the focus of the keyboard.
    func seeFocus(_ element: XCUIElement, file: StaticString = #filePath, line: UInt = #line) {
        wait("\(element) has no focus", file: file, line: line) { element.exists && self.hasFocus(element) }
    }

    private func hasFocus(_ element: XCUIElement) -> Bool {
        element.value(forKey: "hasKeyboardFocus") as? Bool == true
    }

    func seeError(_ text: String, file: StaticString = #filePath, line: UInt = #line) {
        wait("The error is not “\(text)”", file: file, line: line) {
            self.error.exists && self.error.label.contains(text)
        }
    }

    /// An expectation with a predicate would take a second also when `isMet` is true at once.
    func wait(_ message: String, file: StaticString = #filePath, line: UInt = #line, until isMet: () -> Bool) {
        let end = Date(timeIntervalSinceNow: Self.patience)
        while !isMet() {
            guard Date() < end else { return XCTFail(message, file: file, line: line) }
            RunLoop.current.run(until: Date(timeIntervalSinceNow: 0.1))
        }
    }

    func press(_ element: XCUIElement, file: StaticString = #filePath, line: UInt = #line) {
        reach(element, file: file, line: line)
        element.tap()
    }

    /// Some time after a sign-in, iOS may offer to save the password. That question covers the app, so the test says no
    /// to it. It is an alert on some devices and a sheet on others. Returns whether there was a question.
    @discardableResult
    private func refuseToSavePassword() -> Bool {
        let notNow = app.buttons["Not Now"].firstMatch
        guard notNow.exists else { return false }
        notNow.tap()
        return true
    }

    /// Waits until a tap gets to the element.
    private func reach(_ element: XCUIElement, file: StaticString = #filePath, line: UInt = #line) {
        see(element, file: file, line: line)
        wait("\(element) cannot be pressed", file: file, line: line) {
            if element.isEnabled && element.isHittable { return true }
            self.refuseToSavePassword()
            return false
        }
    }

    /// A field that has the focus gets no tap. The tap would open the menu of iOS, which covers other fields.
    func type(_ text: String, into element: XCUIElement, file: StaticString = #filePath, line: UInt = #line) {
        reach(element, file: file, line: line)
        if !hasFocus(element) { element.tap() }
        element.typeText(text)
    }

    /// Puts `text` in the place of what is in the field.
    func replaceText(of element: XCUIElement, with text: String) {
        reach(element)
        // The deletion starts at the end of the text. The cursor is there already if the field has the focus.
        if !hasFocus(element) { element.coordinate(withNormalizedOffset: CGVector(dx: 0.98, dy: 0.5)).tap() }
        let old = element.value as? String ?? ""
        element.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: old.count) + text)
    }

    /// Moves a list until the element is in sight. A list has no elements for the rows that are far below.
    func scroll(to element: XCUIElement) {
        for _ in 0..<12 {
            if element.exists && element.isHittable { return }
            refuseToSavePassword()
            app.swipeUp()
        }
    }

    /// Opens the settings from the root of a tab, for a person with several inventories through their list.
    func openSettings() {
        press(button("account"))
        wait("Nothing opens") { self.button("settings").exists || self.button("open-account").exists }
        if button("settings").exists { press(button("settings")) }
        see(button("open-account"))
    }

    /// Goes to the page before. The tap gets lost when the question about the password comes at the same moment.
    func goBack() {
        let title = app.navigationBars.firstMatch.identifier
        press(app.navigationBars.buttons.firstMatch)
        wait("The page \(title) stays") {
            if self.app.navigationBars.firstMatch.identifier != title { return true }
            if self.refuseToSavePassword() { self.press(self.app.navigationBars.buttons.firstMatch) }
            return false
        }
    }

    /// Opens About and licenses from the first screen, and reads both documents.
    func readAbout() {
        press(button("about"))
        press(button("LICENSE"))
        see(app.staticTexts["legal-text"])
        XCTAssertTrue(app.staticTexts["legal-text"].label.contains("PolyForm"))
        app.navigationBars.buttons.firstMatch.tap()
        press(button("THIRD_PARTY_NOTICES"))
        see(app.staticTexts["legal-text"])
    }

    /// Types the password in the form for a new account, which has to have the focus. iOS may offer a strong password
    /// at that moment. Its panel takes the place of the keyboard, and the letters get lost until somebody closes it.
    func typeNewPassword(_ text: String) {
        seeFocus(newPassword)
        app.typeText(text)
        wait("The password is not complete") {
            if (self.newPassword.value as? String)?.count == text.count { return true }
            let close = self.app.buttons["xmark"].firstMatch
            if close.exists { close.tap() }
            self.replaceText(of: self.newPassword, with: text)
            return false
        }
    }

    /// Goes from the first screen to the sign-in.
    func connect(to address: String) {
        type(address, into: field("address"))
        // A busy simulator sometimes loses a key.
        wait("The address is not complete") { self.field("address").value as? String == address }
        press(button("main-action"))
        seeFocus(field("email"))
    }

    func signIn(as email: String = StubInventario.email, with secret: String = StubInventario.password) {
        type(email + "\n", into: field("email"))
        seeFocus(password)
        XCTAssertEqual(field("email").value as? String, email)
        type(secret, into: password)
        // The field shows a dot for each character.
        wait("The password is not complete") { (self.password.value as? String)?.count == secret.count }
        press(button("main-action"))
    }
}
