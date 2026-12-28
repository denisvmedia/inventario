import XCTest

final class AccessibilityTests: AppTestCase {
    private var world = StubInventario.World()
    private var server: StubServer!

    func testConnectAndSignIn() throws {
        try startAudit()
        launch()
        see(field("address"))
        try audit("G01-connect")
        connect(to: server.address)
        let reveal = button("show-password")
        if !reveal.exists || !reveal.isHittable { scroll(to: reveal) }
        checkFrame(reveal)
        XCTAssertGreaterThanOrEqual(reveal.frame.width, 44)
        XCTAssertGreaterThanOrEqual(reveal.frame.height, 44)
        XCTAssertEqual(password.label, "Password")
        try audit("G02-sign-in")
    }

    func testLists() throws {
        try startAudit()
        launch(on: server.address)
        checkFrame(app.staticTexts["Items"].firstMatch)
        checkFrame(item("Armchair"))
        try auditPage("G03-items")
        press(button("filters"))
        press(app.buttons["Tiles"].firstMatch)
        press(button("apply"))
        wait("Filters stay open") { !self.button("apply").exists }
        let armchair = item("Armchair")
        wait("Tiles have not finished opening") { armchair.exists && armchair.frame.height > armchair.frame.width }
        checkFrame(armchair)
        let title = app.staticTexts["Items"].firstMatch
        if UIDevice.current.userInterfaceIdiom == .phone {
            // The outgoing sheet also has an Items title. Wait for the list header to settle at the top.
            wait("Search overlaps the title") {
                guard title.exists else { return false }
                let frame = title.frame
                return frame.minY < self.app.frame.height / 4 && frame.maxY <= self.search.frame.minY
            }
        }
        try auditPage("G04-tiles")
    }

    func testItem() throws {
        try openCameraItem()
        try auditPage("G06-item")
    }

    // The title and photo tiles move when the item audit changes the text size.
    // Open the viewer from a fresh page with the device's requested size.
    func testPhoto() throws {
        if needsSidebar {
            // In landscape all five tabs fit before the viewer covers them.
            // Start there to avoid repaginating the hidden tabs during the audit.
            try startAudit(items: [3])
            XCUIDevice.shared.orientation = .landscapeLeft
            launch(on: server.address)
            wait("The viewer needs the wide window") { self.app.frame.width > self.app.frame.height }
            openItem("Camera")
            press(app.descendants(matching: .any)["photos"].firstMatch)
        } else {
            try openCameraItem()
            let photo = app.descendants(matching: .any).matching(identifier: "photo-tile").element(boundBy: 1)
            for _ in 0..<8 {
                if photo.exists && photo.isHittable { break }
                app.swipeUp()
            }
            press(photo)
        }
        see(button("share-file"))
        try audit("G08-photo")
    }

    func testForm() throws {
        try startAudit()
        launch(on: server.address)
        if needsSidebar {
            reach(item("Armchair"))
            turnToLandscape()
            press(button("ToggleSideBar"))
            app.typeKey("n", modifierFlags: .command)
        } else {
            openForm()
        }
        checkFrame(app.navigationBars["New item"].staticTexts["New item"].firstMatch)
        checkFrame(field("form-name"))
        if button("hide-keyboard").exists {
            press(button("hide-keyboard"))
            wait("The keyboard still covers the form") { !self.app.keyboards.firstMatch.exists }
        }
        let shortWindow = auditSize == "large" && !needsSidebar
        try audit("G12-edit") {
            // In portrait, enlarging the text recycles the lower rows before XCTest can
            // resolve their captions. Exercise resizing in the shorter window instead.
            if shortWindow {
                self.turnToLandscape()
                self.checkFrame(self.field("form-name"))
                self.keepPicture("G12-edit-landscape")
            }
        }
    }

    // Changing the text size while rotating can leave XCTest waiting for a keyboard
    // animation. Exercise keyboard navigation in a fresh portrait sheet.
    func testFormFocus() throws {
        try startAudit()
        launch(on: server.address)
        openForm()
        checkFrame(field("form-name"))
        // The quantity and brand fields each share a cell with another control.
        type("Camera\n", into: field("form-name"))
        seeFocus(field("form-quantity"))
        reach(field("form-quantity"))
        checkFrame(field("form-quantity"))
        keepPicture("G12-quantity")
        for name in ["brand", "model", "serial", "notes"] {
            press(button("next-field"))
            let control = field("form-\(name)")
            seeFocus(control)
            reach(control)
            checkFrame(control)
            keepPicture("G12-\(name)")
        }
    }

    func testPlaces() throws {
        try startAudit()
        launch(on: server.address)
        press(tab("Places"))
        let kitchen = app.buttons.matching(identifier: "area")
            .matching(NSPredicate(format: "label BEGINSWITH 'Kitchen'")).firstMatch
        reach(kitchen)
        try auditPage("G13-places")
        let attic = app.buttons.matching(identifier: "area")
            .matching(NSPredicate(format: "label BEGINSWITH 'Attic'")).firstMatch
        scroll(to: attic)
        checkFrame(attic)
        print("G13 Attic at \(auditSize ?? ""): \(attic.frame.height) pt")
        XCTAssertGreaterThanOrEqual(attic.frame.height, auditSize == "large" ? 44 : 80)
        if !kitchen.isHittable { app.swipeDown() }
        press(kitchen)
        // The toolbar exists before the push animation ends and the previous page has left.
        reach(button("place-actions"))
        reach(item("Fridge"))
        waitForTab(app.staticTexts["place-about"].firstMatch)
        try auditPage("G13-area")
    }

    func testActivityFilesAndInbox() throws {
        // At the default size a tile deliberately shows one line. XCTest reports every
        // ellipsis as clipping without providing an element. Audit all file kinds and
        // owner counts with compact names here. FilesTests checks the full spoken names
        // of the four elided files, and FileTileTests measures wrapping. At maximum size
        // also run every audit on the original long names.
        let compact = auditSize == "large"
        if compact {
            world = StubInventario.World(StubFiles([
                .init(id: "71", name: "Bill.pdf", type: "application/pdf", kind: "documents", tags: ["receipt"]),
                .init(id: "67", name: "Bicycle", type: "image/jpeg"),
                .init(id: "73", name: "Book.pdf", type: "application/pdf", kind: "documents", tags: ["manual"]),
                .init(id: "14", name: "Frame number", type: "image/jpeg", items: ["2"]),
                .init(id: "74", name: "Lease.pdf", type: "application/pdf", items: ["office", "7"], kind: "documents"),
                .init(id: "75", name: "Data.xml", type: "application/xml", kind: "other", isBackup: true)
            ]))
        }
        try startAudit()
        world.inbox.add(item: "8", "Fridge", type: "white_goods")
        launch(on: server.address)
        press(tab("Activity"))
        see(button("part-upcoming"))
        // The tab buttons appear while the rows still contain redacted placeholders.
        reach(button("activity-entry"))
        waitForTab(button("activity-filter"))
        try auditPage("G14-activity")
        press(tab("Files"))
        let invoice = app.buttons.matching(identifier: "file")
            .matching(NSPredicate(format: "label BEGINSWITH %@", compact ? "Bill.pdf" : "Invoice of the shop.pdf"))
            .firstMatch
        reach(invoice)
        XCTAssertTrue(invoice.label.contains("PDF"), invoice.label)
        try auditPage("G16-files")
        // At the largest text size the floating bar on a mini can put
        // Inbox in its overflow menu. Use the wider bar, then audit in portrait.
        let widen = UIDevice.current.userInterfaceIdiom == .pad && !tab("Inbox").exists
        if widen { turnToLandscape() }
        press(tab("Inbox"))
        if widen {
            reach(button("inbox-entry"))
            XCUIDevice.shared.orientation = .portrait
            wait("The iPad did not return to portrait") { self.app.frame.width < self.app.frame.height }
        }
        waitForTab(button("inbox-entry"))
        try auditPage("G17-inbox")
    }

    func testSettings() throws {
        try startAudit()
        launch(on: server.address)
        openSettings()
        checkFrame(app.navigationBars["Settings"].staticTexts["Settings"].firstMatch)
        checkFrame(button("open-account"))
        try auditPage("G18-settings")
    }

    // On iPadOS 26 the clipping audit can stall if a second screen starts
    // resizing in the process that just rotated and resized Settings.
    func testAccount() throws {
        try startAudit()
        launch(on: server.address)
        openSettings()
        press(button("open-account"))
        see(button("edit-profile"))
        let email = app.staticTexts["account-email"].firstMatch
        see(email)
        XCTAssertEqual(email.label, "Email")
        XCTAssertEqual(email.value as? String, StubInventario.email)
        try auditPage("G18-account")
        // The labels below the profile can leave the viewport as the rows stack.
        // Measure the buttons themselves after scrolling to them at each size.
        checkAccountRow("change-password")
        scroll(to: button("devices"))
        let provider = button("connected-accounts")
        if provider.exists {
            let height = provider.frame.height
            print("G18 connected-accounts at \(auditSize ?? ""): \(height) pt")
            XCTAssertGreaterThanOrEqual(height, auditSize == "large" ? 44 : 100)
        }
        for id in ["devices", "sign-in-history", "access-tokens", "personal-export"] {
            checkAccountRow(id)
        }
        keepPicture("G18-account-actions")
    }

    func testLock() throws {
        try startAudit()
        launch(on: server.address)
        openSettings()
        scroll(to: button("app-lock"))
        press(button("app-lock"))
        // The explanation can fill the initial screen at the largest text size.
        scroll(to: button("main-action"))
        setPin()
        // The delay picker precedes the change button in the list.
        let delay = button("lock-after")
        if !delay.exists || !delay.isHittable { app.swipeDown() }
        scroll(to: delay)
        lockRightAway()
        leaveAndComeBack()
        see(lockScreen)
        // The size checks also resize the floating tabs behind the lock on iPadOS 26.
        // Confirm the lock on return, then audit it before the inventory loads.
        if needsSidebar {
            app.terminate()
            app.launchArguments = []
            app.launch()
            see(lockScreen)
        }
        checkFrame(app.staticTexts["pin-title"].firstMatch)
        try audit("G20-locked")
        enter("86")
        let dots = app.descendants(matching: .any)["pin-dots"].firstMatch
        wait("VoiceOver should report only the count") { dots.exists && dots.label == "2 digits entered" }
        if UIDevice.current.userInterfaceIdiom == .phone {
            turnToLandscape()
            checkFrame(app.staticTexts["pin-title"].firstMatch)
            for key in ["digit-1", "digit-3", "digit-0", "erase"] { checkControl(key) }
            XCTAssertEqual(dots.label, "2 digits entered")
            keepPicture("G20-locked-landscape")
        }
    }

    func testLandscapeCamera() throws {
        try requireAudit()
        try XCTSkipUnless(UIDevice.current.userInterfaceIdiom == .phone, "Checks a short phone window.")
        let server = try startServer()
        for language in ["cs", "ru"] {
            XCUIDevice.shared.orientation = .portrait
            launch(on: server.address, ["-inventario-sample-camera", "on", "-AppleLanguages", "(\(language))"])
            press(button("scan"))
            see(button("shutter"))
            turnToLandscape()
            for key in ["close", "light", "shutter", "pick-photo", "pick-document"] { checkControl(key) }
            checkFrame(app.descendants(matching: .any)["camera-mode"].firstMatch)
            press(button("shutter"))
            for key in ["remove-file", "use-photos", "shutter"] { checkControl(key) }
            keepPicture("G10-camera-landscape-\(language)")
        }
    }
}

private extension AccessibilityTests {
    // iOS 26 exposes the incoming tab before it finishes fading in.
    // Wait for the text to stop changing before sampling its contrast.
    func waitForTab(_ element: XCUIElement) {
        reach(element)
        if #unavailable(iOS 27) {
            var previous = element.screenshot().pngRepresentation
            wait("The content did not finish appearing") {
                let current = element.screenshot().pngRepresentation
                defer { previous = current }
                return current == previous
            }
        }
    }

    func openCameraItem() throws {
        try startAudit()
        launch(on: server.address)
        // A partly visible third row can slip under the tabs as the first two finish growing.
        reach(item("Armchair"))
        type("Camera\n", into: search)
        wait("The search has not filtered the list") { !self.item("Armchair").exists }
        reach(item("Camera"))
        checkControl("clear-search")
        openItem("Camera")
    }

    func checkAccountRow(_ id: String) {
        let row = button(id)
        scroll(to: row)
        reach(row)
        let height = row.frame.height
        print("G18 \(id) at \(auditSize ?? ""): \(height) pt")
        if auditSize == "large" {
            XCTAssertGreaterThanOrEqual(height, 44, id)
            XCTAssertLessThan(height, 100, id)
        } else {
            XCTAssertGreaterThan(height, 100, id)
        }
    }

    func startAudit(items ids: [Int] = [1, 2, 3, 7]) throws {
        try requireAudit()
        server = try finish { [world] in
            try await StubInventario.start(in: world) { request in
                // Keep the sample on screen as it grows. The real long name, service and warranty
                // marks and the single item counted in Kitchen are all present, without filler boxes.
                guard request.method == "GET", let url = URLComponents(string: request.target),
                      url.path == "/api/v1/g/home/commodities" else { return nil }
                let items = StubItems.all.filter { ids.contains($0.id) }
                return StubItems.answer("commodities", url.queryItems ?? [], of: items).map { .json($0) }
            }
        }
    }

    // When the text size changes, iPadOS replaces the five labels of the floating
    // tab bar. Audit them in place first, then resize with the full sidebar visible.
    func auditPage(_ name: String) throws {
        let toggle = button("ToggleSideBar")
        guard UIDevice.current.userInterfaceIdiom == .pad, toggle.exists else { return try audit(name) }
        let close = app.systemButton("ToggleSideBar", "Hide Sidebar", "Hide sidebar")
        try audit(name) {
            XCUIDevice.shared.orientation = .landscapeLeft
            self.wait("The iPad did not turn") { self.app.frame.width > self.app.frame.height }
            self.press(toggle)
            self.keepPicture(name + "-sidebar")
        }
        press(close)
        reach(toggle)
        XCUIDevice.shared.orientation = .portrait
        wait("The iPad did not return to portrait") { self.app.frame.width < self.app.frame.height }
    }

    // The form leaves the five tabs visible and inaccessible behind its sheet on iPadOS 26.
    var needsSidebar: Bool {
        if #available(iOS 27, *) { return false }
        return UIDevice.current.userInterfaceIdiom == .pad
    }

    func turnToLandscape() {
        XCUIDevice.shared.orientation = .landscapeLeft
        wait("The device did not turn") { self.app.frame.width > self.app.frame.height }
    }

    func checkControl(_ id: String) {
        let control = button(id)
        // SwiftUI can still be moving the camera controls between the top and the side after rotation.
        var previous = CGRect.null
        wait("\(id) never reaches a 44-point target") {
            guard control.exists else { return false }
            let frame = control.frame
            defer { previous = frame }
            return frame == previous && frame.width >= 44 && frame.height >= 44
                && self.app.frame.insetBy(dx: -1, dy: -1).contains(frame) && control.isHittable
        }
        checkFrame(control)
        XCTAssertFalse(control.label.isEmpty, id)
        XCTAssertTrue(control.isHittable, id)
        XCTAssertGreaterThanOrEqual(control.frame.width, 44, id)
        XCTAssertGreaterThanOrEqual(control.frame.height, 44, id)
    }
}
