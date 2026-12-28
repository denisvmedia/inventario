import XCTest

/// The viewer as a person uses it. The colors of a chart tell which part of it is at a point of the screen.
final class ViewerScenes: AppTestCase {
    /// How far a part of a file may move while two fingers hold it, of 255 steps from edge to edge.
    private static let slack = 5

    private var server: StubServer!

    override func setUpWithError() throws {
        try super.setUpWithError()
        server = try startServer()
    }

    func testAPhotoFollowsTheFingersAndGoesBackToItsPlace() {
        launch(on: server.address)
        openItem("Camera")
        open(app.descendants(matching: .any).matching(identifier: "photo-tile").element(boundBy: 1))
        seeTitle("Wide")
        checkZoom(ofPhoto: CGSize(width: 3, height: 1))

        app.swipeLeft()
        seeTitle("Tall")
        checkZoom(ofPhoto: CGSize(width: 1, height: 3))

        // A little way down is not far enough, and the photo comes back.
        drag(from: CGVector(dx: 0.5, dy: 0.5), by: CGVector(dx: 0, dy: 0.08))
        see(button("share-file"))
        drag(from: CGVector(dx: 0.5, dy: 0.4), by: CGVector(dx: 0.1, dy: 0.35))
        wait("The viewer stays") { !self.photo.exists }
        // The strip is at the top of the page.
        for _ in 0..<4 where !strip.exists || !strip.isHittable { app.swipeDown() }
        XCTAssertEqual(strip.value as? String, "3 / 3")
    }

    func testAPDFFollowsTheFingersAlsoOnItsSide() {
        launch(on: server.address)
        openItem("Camera")
        open(app.descendants(matching: .any).matching(identifier: "document").firstMatch)
        seeTitle("Color chart")
        see(app.staticTexts["page-number"].firstMatch)
        checkHold(at: CGVector(dx: 0.3, dy: 0.4), "with two taps") { $0.doubleTap() }
        checkPinch(of: app.descendants(matching: .any)["pdf"].firstMatch)

        let middle = color(at: CGVector(dx: 0.5, dy: 0.5))
        XCUIDevice.shared.orientation = .landscapeLeft
        wait("The device does not turn") { self.app.frame.width > self.app.frame.height }
        wait("Another part of the page is in the middle") {
            self.color(at: CGVector(dx: 0.5, dy: 0.5)).isNear(middle, by: Self.slack)
        }

        // Two taps show the whole width again, and the next two enlarge it. There is no pinch here, because XCTest puts
        // the fingers next to the middle of a device on its side.
        let step = scale(near: CGVector(dx: 0.5, dy: 0.5))
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).doubleTap()
        wait("The page is as large as before") { self.scale(near: CGVector(dx: 0.5, dy: 0.5)) > step * 1.3 }
        checkHold(at: CGVector(dx: 0.4, dy: 0.6), "on its side") { $0.doubleTap() }
        reach("The edge of the page", from: CGVector(dx: 0.8, dy: 0.6), by: CGVector(dx: -0.6, dy: 0)) {
            let row = stride(from: 0.5, to: 1, by: 0.01).map { CGVector(dx: $0, dy: 0.6) }
            return self.colors(at: row).contains { $0.red > 248 }
        }
        XCUIDevice.shared.orientation = .portrait
    }

    /// Also a person who may only look can open and share every file.
    func testAPersonWhoMayOnlyLookSeesEveryKindOfFile() {
        launch(on: server.address, with: StubInventario.passwordOfViewer)
        openItem("Camera")
        open(app.descendants(matching: .any).matching(identifier: "document").element(boundBy: 1))
        seeTitle("Packing list")
        let text = app.textViews["text"].firstMatch
        see(text)
        XCTAssertTrue((text.value as? String)?.contains("120. Something") == true)

        app.swipeLeft()
        seeTitle("Insurance")
        seeOfficeFile(app.webViews.staticTexts["Insurance of the camera"].firstMatch)
        app.swipeLeft()
        seeTitle("Damaged letter")
        seeOfficeFile(app.staticTexts["This file has no preview in the app."].firstMatch)
        app.swipeLeft()
        seeTitle("Shutter")
        see(button("play"))
        app.swipeLeft()
        seeTitle("Firmware")
        see("This file has no preview in the app.")

        press(button("file-actions"))
        see(app.buttons["Save to device"].firstMatch)
        XCTAssertFalse(app.buttons["Remove attachment"].exists)
        press(app.buttons["Open in another app"].firstMatch)
        see(app.otherElements["ActivityListView"].firstMatch)
    }

    // MARK: - Steps

    private var photo: XCUIElement { app.descendants(matching: .any)["photo"].firstMatch }
    private var strip: XCUIElement { app.descendants(matching: .any)["photos"].firstMatch }

    /// Opens a file from the page of its item, where it is below the facts.
    private func open(_ file: XCUIElement) {
        // The page has no elements for what is far below, and the files come a moment after it.
        for _ in 0..<8 where !file.waitForExistence(timeout: 2) || !file.isHittable {
            savePasswordLater()
            app.swipeUp()
        }
        press(file)
    }

    /// The system starts a process for the first office file, and a busy Mac needs up to half a minute for that.
    private func seeOfficeFile(_ text: XCUIElement) {
        for _ in 0..<3 where !text.exists { _ = text.waitForExistence(timeout: Self.patience) }
        see(text)
    }

    private func seeTitle(_ title: String) {
        wait("The title is not \(title)") {
            let element = self.app.descendants(matching: .any)["viewer-title"].firstMatch
            return element.exists && element.label.contains(title)
        }
    }

    /// Enlarges a photo with two taps and with two fingers, moves it to each edge, and lets it rest again. `shape` is
    /// its width and its height.
    private func checkZoom(ofPhoto shape: CGSize) {
        let window = app.frame.size
        let fit = min(window.width / shape.width, window.height / shape.height)
        // The part of the window that the photo has at rest.
        let rest = CGSize(width: shape.width * fit / window.width, height: shape.height * fit / window.height)
        func place(_ across: CGFloat, _ down: CGFloat) -> CGVector {
            CGVector(dx: 0.5 + (across - 0.5) * rest.width, dy: 0.5 + (down - 0.5) * rest.height)
        }
        wait("The photo is not there") { self.color(at: place(0.5, 0.5)).isNear(Color(red: 127, green: 127), by: 6) }
        let step = scale(near: place(0.5, 0.5))

        checkHold(at: place(0.3, 0.7), "with two taps") { $0.doubleTap() }
        wait("The bars stay") { !self.button("share-file").exists }
        // The middle of the window has another part of the photo now than its middle.
        checkPinch(of: photo)
        XCTAssertGreaterThan(step / scale(near: CGVector(dx: 0.5, dy: 0.5)), 3.5)

        // Its edges get as far as they are at rest, and nothing closes the viewer.
        reach("The top", from: CGVector(dx: 0.5, dy: 0.3), by: CGVector(dx: 0, dy: 0.5)) {
            self.color(at: place(0.5, 0.03)).green < 12
        }
        reach("The bottom", from: CGVector(dx: 0.5, dy: 0.8), by: CGVector(dx: 0, dy: -0.5)) {
            self.color(at: place(0.5, 0.97)).green > 243
        }
        reach("The right side", from: CGVector(dx: 0.9, dy: 0.5), by: CGVector(dx: -0.8, dy: 0)) {
            self.color(at: place(0.97, 0.5)).red > 243
        }
        XCTAssertTrue(photo.exists)

        app.doubleTap()
        see(button("share-file"))
        wait("The photo is not at rest") {
            self.color(at: place(0.5, 0.5)).isNear(Color(red: 127, green: 127), by: 6)
                && self.scale(near: place(0.5, 0.5)) > step * 0.9
        }
    }

    /// The fingers of a test start in the middle, a few points from each other. An iPad waits until they are farther
    /// apart, so they go on until the file gets larger.
    private func checkPinch(of file: XCUIElement) {
        let middle = CGVector(dx: 0.5, dy: 0.5)
        checkHold(at: middle, "with two fingers") { _ in
            let step = self.scale(near: middle)
            for scale in [2, 4, 8] as [CGFloat] where self.scale(near: middle) > step / 1.3 {
                file.pinch(withScale: scale, velocity: scale)
            }
        }
    }

    /// The part of the file at a point of the window has to be there after `work`, too.
    private func checkHold(at place: CGVector, _ way: String, _ work: (XCUICoordinate) -> Void) {
        var before = color(at: place)
        wait("The file still moves") {
            defer { before = self.color(at: place) }
            return self.color(at: place) == before
        }
        let step = scale(near: place)
        work(app.coordinate(withNormalizedOffset: place))
        wait("The file is not larger \(way)") { self.scale(near: place) < step / 1.3 }
        var after = Color(red: 0, green: 0)
        wait("Another part is under the fingers \(way): \(after) instead of \(before)") {
            after = self.color(at: place)
            return after.isNear(before, by: Self.slack)
        }
    }

    /// Moves the file until one of its edges is there.
    private func reach(_ edge: String, from start: CGVector, by way: CGVector, _ isThere: () -> Bool) {
        for _ in 0..<8 where !isThere() { drag(from: start, by: way) }
        wait("\(edge) is out of reach", until: isThere)
    }

    private func drag(from start: CGVector, by way: CGVector) {
        app.coordinate(withNormalizedOffset: start).press(
            forDuration: 0.05,
            thenDragTo: app.coordinate(
                withNormalizedOffset: CGVector(dx: start.dx + way.dx, dy: start.dy + way.dy)
            ), withVelocity: .fast, thenHoldForDuration: 0.1
        )
    }

    // MARK: - Colors

    private struct Color: Equatable, CustomStringConvertible {
        var red: Int
        var green: Int
        var description: String { "red \(red), green \(green)" }

        func isNear(_ other: Color, by slack: Int) -> Bool {
            abs(red - other.red) <= slack && abs(green - other.green) <= slack
        }
    }

    private func color(at place: CGVector) -> Color { colors(at: [place])[0] }

    private func colors(at places: [CGVector]) -> [Color] {
        // The one of the app is cut off when the device is on its side.
        let picture = XCUIScreen.main.screenshot().image
        let format = UIGraphicsImageRendererFormat()
        (format.scale, format.preferredRange) = (1, .standard)
        return places.map { place in
            // One point of the screen, whichever way the device is held.
            let point = CGPoint(x: place.dx * picture.size.width, y: place.dy * picture.size.height)
            let image = UIGraphicsImageRenderer(size: CGSize(width: 1, height: 1), format: format).image { _ in
                picture.draw(at: CGPoint(x: -point.x.rounded(.down), y: -point.y.rounded(.down)))
            }
            var pixel: [UInt8] = [0, 0, 0, 0]
            let context = CGContext(
                data: &pixel, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4,
                space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue
            )
            image.cgImage.map { context?.draw($0, in: CGRect(x: 0, y: 0, width: 1, height: 1)) }
            return Color(red: Int(pixel[0]), green: Int(pixel[1]))
        }
    }

    /// How much the red grows on a tenth of the window. The larger the file, the less.
    private func scale(near place: CGVector) -> Double {
        let ends = colors(at: [
            CGVector(dx: place.dx - 0.05, dy: place.dy), CGVector(dx: place.dx + 0.05, dy: place.dy)
        ])
        return Double(max(ends[1].red - ends[0].red, 1))
    }
}
