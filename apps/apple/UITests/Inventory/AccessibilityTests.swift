import XCTest

final class AccessibilityTests: AppTestCase {
    private var world = StubInventario.World()
    private var server: StubServer!

    override func setUpWithError() throws {
        // The base setup restores portrait. The form and viewer can then request
        // landscape before launching. Replacing a running app during either
        // rotation can crash SpringBoard and leave later audits in portrait.
        if #unavailable(iOS 27), auditSize != nil, app.state != .notRunning {
            app.terminate()
        }
        try super.setUpWithError()
    }

    func testConnectAndSignIn() throws {
        try startAudit()
        launch()
        see(field("address"))
        try audit("G01-connect")
        connect(to: server.address)
        checkPasswordButton()
        try audit("G02-sign-in")
    }

    func testLists() throws {
        try startAudit()
        launch(on: server.address)
        checkFrame(app.staticTexts["Items"].firstMatch)
        checkFrame(item("Armchair"))
        // After the camera rotates back the hierarchy can already be present behind a blank window.
        reach(button("filters"))
        try auditPage("G03-items")
        // Start the tile check without an earlier resize of the floating tab bar.
        if UIDevice.current.userInterfaceIdiom == .pad { launch(on: server.address) }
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
        reach(button("share-file"))
        checkGrowth(app.descendants(matching: .any)["viewer-title"].firstMatch, at: 75)
        // Do not turn a live, full-screen viewer back to portrait during the next launch.
        defer { if needsSidebar { app.terminate() } }
        try audit("G08-photo")
    }

    func testForm() throws {
        try startAudit()
        launchForm(sidebar: needsSidebar)
        try audit("G12-edit") {
            guard self.auditSize == "large", !self.needsSidebar else { return }
            // In portrait, enlarging the text recycles the lower rows before XCTest can
            // resolve their captions. Keep the portrait contrast and clipping passes.
            if UIDevice.current.userInterfaceIdiom == .pad {
                // Start with the sheet at its final width so the rotation does not
                // replace the labels just before the Dynamic Type pass.
                self.launchForm(sidebar: true)
            } else {
                self.turnToLandscape()
                self.checkFrame(self.field("form-name"))
            }
            self.keepPicture("G12-edit-landscape")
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
        waitForTab(kitchen)
        try auditPage("G13-places")
        if needsSidebar {
            // The window returns to portrait before the area buttons get valid hit points.
            // Wait for the visible row to settle before scroll(to:) asks about the next row.
            var previous = CGRect.null
            wait("The Places rows did not settle after rotation") {
                let frame = (try? kitchen.snapshot())?.frame ?? .null
                defer { previous = frame }
                return !frame.isEmpty && frame == previous && self.app.frame.intersects(frame)
            }
        }
        let attic = app.buttons.matching(identifier: "area")
            .matching(NSPredicate(format: "label BEGINSWITH 'Attic'")).firstMatch
        scroll(to: attic)
        checkFrame(attic)
        print("G13 Attic at \(auditSize ?? ""): \(attic.frame.height) pt")
        XCTAssertGreaterThanOrEqual(attic.frame.height, auditSize == "large" ? 44 : 80)
        // Kitchen can remain tappable after scrolling to Attic. On iOS 27 the compact
        // navigation bar then carries over and has no separate large subtitle.
        if UIDevice.current.userInterfaceIdiom == .phone || !kitchen.isHittable { app.swipeDown() }
        press(kitchen)
        // The toolbar exists before the push animation ends and the previous page has left.
        reach(button("place-actions"))
        reach(item("Fridge"))
        let about = app.staticTexts["place-about"].firstMatch
        waitForTab(about)
        checkGrowth(about, at: 40)
        if UIDevice.current.userInterfaceIdiom == .phone { checkGrowth(item("Fridge"), at: 105) }
        try auditPage("G13-area")
    }

    func testActivityFilesAndInbox() throws {
        // Keep every sample name and owner count. FilesTests exercises the extra pages of
        // repeated PDFs, whose third row scrolls behind the upload button and tab bar on iOS 26.
        world = StubInventario.World(StubFiles(StubFiles.samples))
        try startAudit()
        world.inbox.add(item: "8", "Fridge", type: "white_goods")
        launch(on: server.address)
        press(tab("Activity"))
        see(button("part-upcoming"))
        // The tab buttons appear while the rows still contain redacted placeholders.
        reach(button("activity-entry"))
        waitForTab(button("activity-filter"))
        checkActivityGrowth()
        try auditPage("G14-activity", reopen: ("Activity", button("activity-entry")))
        press(tab("Files"))
        let invoice = app.buttons.matching(identifier: "file")
            .matching(NSPredicate(format: "label BEGINSWITH %@", "Invoice of the shop.pdf"))
            .firstMatch
        reach(invoice)
        XCTAssertTrue(invoice.label.contains("PDF"), invoice.label)
        try auditPage("G16-files", reopen: ("Files", invoice))
        // After resizing Activity and Files on iOS 26, XCTest can lose every
        // Inbox filter in the next Dynamic Type measurement. The iPad already
        // relaunched in portrait after checking the Files sidebar.
        if #unavailable(iOS 27), UIDevice.current.userInterfaceIdiom == .phone {
            launch(on: server.address)
            reach(item("Armchair"))
        }
        selectInbox()
        waitForTab(button("inbox-entry"))
        checkAccountButton()
        checkGrowth(button("reason-"), at: 52)
        try auditPage("G17-inbox", reopen: ("Inbox", button("inbox-entry")))
    }

    func testSettings() throws {
        try startAudit()
        launch(on: server.address)
        openSettings()
        checkFrame(app.navigationBars["Settings"].staticTexts["Settings"].firstMatch)
        checkFrame(button("open-account"))
        if UIDevice.current.userInterfaceIdiom == .phone { checkGrowth(button("open-account"), at: 100) }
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
        // The account transition can still be running when the email first appears.
        if needsSidebar { waitForTab(button("edit-profile")) }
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
            app.launchForTest()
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

private extension AccessibilityTests {
    func launchForm(sidebar: Bool) {
        if sidebar { XCUIDevice.shared.orientation = .landscapeLeft }
        launch(on: server.address)
        if sidebar {
            wait("The form needs the wide window") { self.app.frame.width > self.app.frame.height }
            reach(item("Armchair"))
            // On iPadOS 26 the first key can be lost even on a fresh launch at maximum
            // text size. Send Escape on the root list before opening the sidebar. A touch
            // on the scan menu would collapse the sidebar and expose the tabs behind the sheet.
            if #unavailable(iOS 27) {
                app.typeKey(XCUIKeyboardKey.escape.rawValue, modifierFlags: [])
                reach(item("Armchair"))
            }
            press(button("ToggleSideBar"))
            // The sidebar takes focus as it opens. Wait until it can be closed before typing.
            reach(sidebarCloseButton)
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

    var sidebarCloseButton: XCUIElement {
        // iPadOS 26 exposes ToggleSideBar when collapsed and ToggleSidebar when expanded.
        app.systemButton("ToggleSidebar", "Hide Sidebar", "Hide sidebar")
    }

    // When the text size changes, iPadOS replaces the five labels of the floating
    // tab bar. Audit them in place first, then resize with the full sidebar visible.
    func auditPage(_ name: String, reopen: (title: String, row: XCUIElement)? = nil) throws {
        let toggle = button("ToggleSideBar")
        guard UIDevice.current.userInterfaceIdiom == .pad, toggle.exists else { return try audit(name) }
        // A live rotation during the iPadOS 26 and 27 tab audits can leave XCTest
        // waiting a minute per action. Reopen the same tab and row at the final size.
        try audit(name) {
            if reopen != nil { self.app.terminate() }
            XCUIDevice.shared.orientation = .landscapeLeft
            if let reopen {
                self.launch(on: self.server.address)
                self.press(self.tab(reopen.title))
                self.reach(reopen.row)
            }
            self.wait("The iPad did not turn") { self.app.frame.width > self.app.frame.height }
            self.pressAfterRotation(toggle)
            self.keepPicture(name + "-sidebar")
        }
        press(sidebarCloseButton)
        reach(toggle)
        if reopen != nil { app.terminate() }
        XCUIDevice.shared.orientation = .portrait
        if reopen != nil {
            launch(on: server.address)
            reach(item("Armchair"))
        }
        wait("The iPad did not return to portrait") { self.app.frame.width < self.app.frame.height }
    }

    // The form leaves the five tabs visible and inaccessible behind its sheet on iPadOS 26.
    var needsSidebar: Bool {
        if #available(iOS 27, *) { return false }
        return UIDevice.current.userInterfaceIdiom == .pad
    }
}
