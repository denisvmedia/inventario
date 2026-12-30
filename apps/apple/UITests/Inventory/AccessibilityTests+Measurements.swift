import XCTest

extension AccessibilityTests {
    func checkFirstTile(_ tile: XCUIElement) {
        // On a short phone the first tile can extend below the window at maximum size.
        // Check the whole tile after a short drag, then audit the original viewport.
        if UIDevice.current.userInterfaceIdiom == .phone, auditSize == "accessibility-extra-extra-extra-large",
           tile.frame.maxY > app.frame.maxY {
            let start = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.68))
            let end = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.38))
            start.press(forDuration: 0.08, thenDragTo: end, withVelocity: .slow, thenHoldForDuration: 0.3)
            keepPicture("G04-first-tile")
            checkFrame(tile)
            app.swipeDown()
        } else {
            checkFrame(tile)
        }
    }

    // iOS 26 exposes the incoming tab before it finishes fading in.
    // Wait for the text to stop changing before sampling its contrast.
    func waitForTab(_ element: XCUIElement) {
        reach(element)
        waitForAppearance(element)
    }

    func waitForAppearance(_ element: XCUIElement) {
        if #unavailable(iOS 27) {
            var previous = element.screenshot().pngRepresentation
            wait("The content did not finish appearing") {
                let current = element.screenshot().pngRepresentation
                defer { previous = current }
                return current == previous
            }
        }
    }

    // Independently verify the change in height between real launches on iOS 26.
    // The thresholds lie between the measured default and maximum heights.
    func checkGrowth(_ element: XCUIElement, at threshold: CGFloat) {
        guard #unavailable(iOS 27) else { return }
        see(element)
        let height = element.frame.height
        print("\(element.identifier) at \(auditSize ?? ""): \(height) pt")
        XCTAssertGreaterThan(height, 0)
        if auditSize == "large" {
            XCTAssertLessThan(height, threshold)
        } else {
            XCTAssertGreaterThan(height, threshold)
        }
    }

    func checkActivityGrowth() {
        checkGrowth(button("part-upcoming"), at: 52)
        guard #unavailable(iOS 27), UIDevice.current.userInterfaceIdiom == .phone else { return }
        checkGrowth(button("activity-filter"), at: 50)
        for part in ["loans", "services", "maintenance"] {
            checkGrowth(button("part-\(part)"), at: 52)
        }
    }

    func checkPlaceGrowth(_ kitchen: XCUIElement) {
        guard #unavailable(iOS 27), UIDevice.current.userInterfaceIdiom == .phone else { return }
        let livingRoom = app.buttons.matching(identifier: "area")
            .matching(NSPredicate(format: "label BEGINSWITH 'Living room'")).firstMatch
        checkGrowth(button("location"), at: 100)
        checkGrowth(livingRoom, at: 100)
        checkGrowth(kitchen, at: 100)
    }

    func checkInboxGrowth() {
        checkGrowth(button("reason-"), at: 52)
        guard #unavailable(iOS 27), UIDevice.current.userInterfaceIdiom == .phone else { return }
        checkGrowth(button("reason-draft"), at: 52)
        checkGrowth(button("inbox-entry"), at: 105)
    }

    func checkPasswordButton() {
        let reveal = button("show-password")
        if !reveal.exists || !reveal.isHittable { scroll(to: reveal) }
        checkFrame(reveal)
        XCTAssertGreaterThanOrEqual(reveal.frame.width, 44)
        XCTAssertGreaterThanOrEqual(reveal.frame.height, 44)
        XCTAssertEqual(password.label, "Password")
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

    func turnToLandscape() {
        XCUIDevice.shared.orientation = .landscapeLeft
        wait("The device did not turn") { self.app.frame.width > self.app.frame.height }
    }

    func selectInbox() {
        let widen = UIDevice.current.userInterfaceIdiom == .pad && !tab("Inbox").exists
        if widen {
            turnToLandscape()
            pressAfterRotation(tab("Inbox"))
        } else {
            press(tab("Inbox"))
        }
        if widen {
            reach(button("inbox-entry"))
            XCUIDevice.shared.orientation = .portrait
            wait("The iPad did not return to portrait") { self.app.frame.width < self.app.frame.height }
        }
    }

    func pressAfterRotation(_ control: XCUIElement) {
        // On iPadOS 26 the sidebar button and overflow tabs can appear before
        // they have a valid hit point. Even asking for isHittable can fail XCTest.
        if #unavailable(iOS 27) {
            var previous = CGRect.null
            wait("\(control) did not settle after rotation") {
                guard control.exists, let frame = try? control.snapshot().frame else {
                    previous = .null
                    return false
                }
                defer { previous = frame }
                return !frame.isEmpty && frame == previous && self.app.frame.contains(frame)
            }
            // Account can still be animating with the final frame already in place.
            waitForAppearance(control)
        }
        press(control)
    }

    func checkAccountButton() {
        // The badge and its action are one control, including when there is no profile picture.
        let account = button("account")
        XCTAssertEqual(account.label, "Settings")
        XCTAssertEqual(account.value as? String, "MP")
    }
}
