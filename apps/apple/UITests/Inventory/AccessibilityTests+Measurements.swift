import XCTest

extension AccessibilityTests {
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
}
