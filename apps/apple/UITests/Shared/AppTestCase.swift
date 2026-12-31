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
        // The test before can end in landscape. When its app is still turning as the next one starts, the window of the
        // new app can stay black on iOS 26.
        if XCUIDevice.shared.orientation != .portrait { app.terminate() }
        XCUIDevice.shared.orientation = .portrait
    }

    /// Starts the app as it is after its installation.
    func launch(_ arguments: String...) { launch(arguments) }

    private func launch(_ arguments: [String]) {
        app.launchForTest(["-inventario-reset"] + arguments)
    }

    /// Keeps a picture of the app. `tools/test.sh` puts it into a file with this name, so a name is used once.
    func keepPicture(_ name: String) {
        let picture: XCTAttachment
        #if targetEnvironment(simulator)
        if app.frame.width > app.frame.height && app.state == .runningForeground {
            // In landscape XCTest crops the portrait buffer to the rotated app bounds, losing the right
            // side of the app. Use the full simulator display and bake the orientation into the PNG.
            let screen = XCUIScreen.main.screenshot().image
            let format = UIGraphicsImageRendererFormat()
            format.scale = screen.scale
            let renderer = UIGraphicsImageRenderer(size: screen.size, format: format)
            let image = renderer.image { _ in screen.draw(at: .zero) }
            XCTAssertGreaterThan(image.size.width, image.size.height, name)
            picture = XCTAttachment(image: image)
        } else {
            picture = XCTAttachment(screenshot: app.screenshot())
        }
        #else
        picture = XCTAttachment(screenshot: app.screenshot())
        #endif
        picture.name = name
        picture.lifetime = .keepAlways
        add(picture)
    }

    /// Signs in with a test account without typing into the sign-in form.
    func launch(
        on address: String, as email: String = StubInventario.email, with secret: String = StubInventario.password,
        _ arguments: [String] = []
    ) {
        launch(["-inventario-sign-in", address, email, secret] + arguments)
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

    func startServer(delay: Duration = .zero, offersProvider: Bool = false) throws -> StubServer {
        try finish { try await StubInventario.start(delay: delay, offersProvider: offersProvider) }
    }

    func button(_ id: String) -> XCUIElement { app.buttons[id].firstMatch }
    func field(_ id: String) -> XCUIElement { app.textFields[id].firstMatch }
    /// The search field of a list. SwiftUI makes it a search field for VoiceOver.
    var search: XCUIElement { app.searchFields["search"].firstMatch }
    /// An item in a list. The name comes first in its label.
    func item(_ name: String) -> XCUIElement {
        app.buttons.matching(identifier: "item").matching(NSPredicate(format: "label BEGINSWITH %@", name)).firstMatch
    }

    /// Opens the page of an item from the list. The question about the password can take the tap away.
    func openItem(_ name: String) {
        let title = app.staticTexts["item-name"].firstMatch
        wait("The page of \(name) does not open") {
            self.savePasswordLater()
            let row = self.item(name)
            if row.exists && row.isHittable { row.tap() }
            return title.waitForExistence(timeout: 5)
        }
    }

    /// Opens the form for a new item without the camera. The question about the password can come during the long
    /// press, and then there is no menu. A busy simulator can take the long press for a tap, which opens the camera.
    func openForm() {
        let (scan, byHand, close) = (button("scan"), button("add-by-hand"), button("close"))
        for _ in 0..<3 where !byHand.exists {
            if close.exists { press(close) }
            reach(scan)
            scan.press(forDuration: 1.2)
            _ = byHand.waitForExistence(timeout: 5)
        }
        press(byHand)
        see(field("form-name"))
    }

    /// Opens the menu of the page of an item and chooses an entry by its title.
    func choose(_ entry: String) {
        press(button("item-actions"))
        press(app.buttons[entry].firstMatch)
    }

    /// Pulls the page of an item down for a refresh. The finger starts on its name or on another part of its head.
    func pullItemPage(from part: String = "item-name") {
        let page = app.scrollViews.containing(.any, identifier: "item-name").firstMatch
        let start = app.descendants(matching: .any)[part].firstMatch
            .coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        start.press(forDuration: 0.1, thenDragTo: page.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.95)))
    }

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
        var shown = ""
        wait("The error is not “\(text)” but “\(shown)”", file: file, line: line) {
            shown = self.error.exists ? self.error.label : ""
            return shown.contains(text)
        }
    }

    /// An expectation with a predicate would take a second also when `isMet` is true at once.
    ///
    /// It looks at least three times. After a web page has closed, one look can take a minute and find nothing.
    func wait(
        _ message: @autoclosure () -> String, file: StaticString = #filePath, line: UInt = #line,
        until isMet: () -> Bool
    ) {
        let end = Date(timeIntervalSinceNow: Self.patience)
        var looks = 1
        while !isMet() {
            guard Date() < end || looks < 3 else { return XCTFail(message(), file: file, line: line) }
            looks += 1
            RunLoop.current.run(until: Date(timeIntervalSinceNow: 0.1))
        }
    }

    func press(_ element: XCUIElement, file: StaticString = #filePath, line: UInt = #line) {
        reach(element, file: file, line: line)
        element.tap()
    }

    /// Some time after a sign-in, iOS may offer to save the password. That question covers the app, so the test says no
    /// to it. It is an alert on some devices and a sheet on others, and it speaks the language of the device, not of
    /// the test. Returns whether there was a question.
    @discardableResult
    func savePasswordLater() -> Bool {
        let notNow = app.systemButton("Not Now", "Не сейчас")
        guard notNow.exists else { return false }
        notNow.tap()
        return true
    }

    /// Waits until a tap gets to the element, and until it stays in its place, because a form moves with the keyboard.
    func reach(_ element: XCUIElement, file: StaticString = #filePath, line: UInt = #line) {
        see(element, file: file, line: line)
        waitForTheKeyboard()
        var place = CGRect.null
        wait("\(element) cannot be pressed", file: file, line: line) {
            let old = place
            place = element.exists ? element.frame : .null
            if element.isEnabled && element.isHittable { return place == old }
            self.savePasswordLater()
            return false
        }
    }

    /// A real device hides its keyboard while a test types, because the test works like a keyboard on a cable. About
    /// two seconds later the keyboard comes back and moves the form, and a tap at that moment gets lost. A simulator
    /// keeps it on the screen. The panel for a strong password takes its place for good, so this has an end.
    private func waitForTheKeyboard() {
        #if !targetEnvironment(simulator)
        let focused = app.descendants(matching: .any)
            .matching(NSPredicate(format: "hasKeyboardFocus == true")).firstMatch
        let keyboard = app.keyboards.firstMatch
        let end = Date(timeIntervalSinceNow: 4)
        // Only the bar above the keys stays.
        while Date() < end, focused.exists, (try? keyboard.snapshot())?.frame.height ?? 0 < 150 {
            RunLoop.current.run(until: Date(timeIntervalSinceNow: 0.1))
        }
        #endif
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

    /// Moves a list until the element is in sight. A list has no elements for the rows that are far below, and the
    /// button at the lower edge of a form covers what scrolls behind it.
    func scroll(to element: XCUIElement, towardTop: Bool = false) {
        let cover = button("main-action")
        // At the largest text size on a landscape phone, twelve half-page drags reach only the
        // Data heading above Reports. Allow the same number of full pages as in portrait.
        let drags = app.frame.width > app.frame.height ? 24 : 12
        for _ in 0..<drags {
            if element.exists && element.isHittable {
                // The button can go away in between, with its sheet.
                let frame = element.frame
                let covered = cover.exists ? (try? cover.snapshot())?.frame ?? .null : .null
                if covered == frame || !covered.intersects(frame) { return }
            }
            savePasswordLater()
            app.scrollPage(towardTop: towardTop)
        }
    }

    /// Opens the settings from the root of a tab, for a person with several inventories through their list.
    func openSettings() {
        press(button("account"))
        finishOpeningSettings()
    }

    func finishOpeningSettings() {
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
            if self.savePasswordLater() { self.press(self.app.navigationBars.buttons.firstMatch) }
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
        wait("The password is not complete. \(buttonsInSight)") {
            if (self.newPassword.value as? String)?.count == text.count { return true }
            // The panel is not the same in each version of iOS.
            let ways = ["xmark", "Choose My Own Password", "Close"].map { self.app.buttons[$0].firstMatch }
            ways.first { $0.exists && $0.isHittable }?.tap()
            self.replaceText(of: self.newPassword, with: text)
            return false
        }
    }

    /// Tells in the log of a run what iOS has put in front of the app.
    private var buttonsInSight: String {
        let names = app.buttons.allElementsBoundByIndex.filter { $0.exists && $0.isHittable }
            .map { $0.identifier.isEmpty ? $0.label : $0.identifier }
        return "Buttons: \(names.joined(separator: ", "))"
    }

    /// Goes from the first screen to the sign-in.
    func connect(to address: String) {
        type(address, into: field("address"))
        // A busy simulator sometimes loses a key.
        wait("The address is not complete") { self.field("address").value as? String == address }
        // On iPad, submitting with Return can leave XCTest waiting a minute for the keyboard
        // animation at every later step. StartTests.testReturnConnects still exercises Return.
        let connect = button("main-action")
        if UIDevice.current.userInterfaceIdiom == .pad && connect.exists && connect.isHittable {
            press(connect)
        } else {
            field("address").typeText("\n")
        }
        // The keyboard opens only when the server is quick, and `type` taps a field that does not have it.
        see(field("email"))
    }

    func signIn(as email: String = StubInventario.email, with secret: String = StubInventario.password) {
        type(email + "\n", into: field("email"))
        seeFocus(password)
        XCTAssertEqual(field("email").value as? String, email)
        type(secret, into: password)
        // The field shows a dot for each character.
        wait("The password is not complete") { (self.password.value as? String)?.count == secret.count }
        password.typeText("\n")
    }
}

extension XCUIApplication {
    /// Tests use English labels unless a scenario asks for another language. A launch on a
    /// physical device can otherwise use the system language even with an English test plan.
    func launchForTest(_ arguments: [String] = []) {
        let language = arguments.contains("-AppleLanguages") ? [] : ["-AppleLanguages", "(en)"]
        launchArguments = language + arguments
        launch()
    }
}

extension XCUIElement {
    func scrollPage(towardTop: Bool) {
        guard frame.width > frame.height else {
            if towardTop { swipeDown() } else { swipeUp() }
            return
        }
        // In landscape a swipe on the whole application can leave the list still.
        // Drag inside the detail column and above the floating tab bar.
        let lower = coordinate(withNormalizedOffset: CGVector(dx: 0.65, dy: 0.72))
        let upper = coordinate(withNormalizedOffset: CGVector(dx: 0.65, dy: 0.24))
        let (start, end) = towardTop ? (upper, lower) : (lower, upper)
        start.press(forDuration: 0.08, thenDragTo: end, withVelocity: .slow, thenHoldForDuration: 0.2)
    }

    /// A button of the system, which speaks the language of the device and not of the test. `names` has what it says in
    /// English and in the language of the iPad that the tests run on. One with an identifier needs only that.
    func systemButton(_ names: String...) -> XCUIElement {
        buttons.matching(NSPredicate(format: "label IN %@ OR identifier IN %@", names, names)).firstMatch
    }
}

extension AppTestCase {
    /// SwiftUI can expose the whole row as a switch. On a narrow phone, 95% of its
    /// width can land on the outside edge of the track. Aim inside the trailing control.
    func tapSwitch(_ element: XCUIElement, file: StaticString = #filePath, line: UInt = #line) {
        reach(element, file: file, line: line)
        let inset = min(40, element.frame.width / 2)
        element.coordinate(withNormalizedOffset: CGVector(dx: 1, dy: 0.5))
            .withOffset(CGVector(dx: -inset, dy: 0)).tap()
    }
}
