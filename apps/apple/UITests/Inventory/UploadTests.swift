import XCTest

/// How a file gets to an item, also when the server is away.
final class UploadTests: AppTestCase {
    /// The name that `SamplePhoto` gives in the app.
    private let photo = "Sample photo.jpeg"

    func testAPhotoWaitsUntilTheServerIsBack() throws {
        let world = StubInventario.World()
        let files = world.files
        var server = try finish { try await StubInventario.start(in: world) }
        let port = server.port
        launch(on: server.address, ["-inventario-sample-photo"])
        openItem("Bicycle")

        try finish { [server] in await server.stop() }
        addPhoto()
        see(uploads)
        XCTAssertTrue(uploads.label.contains("1 file is not uploaded yet"), uploads.label)
        XCTAssertTrue(uploads.label.contains("Kept on this device"), uploads.label)
        XCTAssertEqual(files.names(of: "2").count, 1)

        // A network failure retries on the queue's 30-second tick. A tap at the old position of Retry
        // after that tick can open the service record under the vanished card. Wait for the automatic
        // try to reach the new size limit. Only an explicit retry can send a file refused with 413.
        files.limitUploads(true)
        server = try finish { try await StubInventario.start(in: world, port: port) }
        let refused = app.descendants(matching: .any).matching(identifier: "uploads-failed")
            .matching(NSPredicate(format: "label CONTAINS %@", "larger than the upload limit")).firstMatch
        XCTAssertTrue(refused.waitForExistence(timeout: 60))
        XCTAssertEqual(files.names(of: "2").count, 1)
        files.limitUploads(false)
        press(button("retry-uploads"))
        wait("The photo did not arrive") { files.names(of: "2").contains(self.photo) }
        wait("The card stays") { !self.uploads.exists }
        XCTAssertEqual(files.names(of: "2").filter { $0 == photo }.count, 1)
        let tiles = app.descendants(matching: .any).matching(identifier: "photo-tile")
            .matching(NSPredicate(format: "label == %@", photo))
        for _ in 0..<6 where !tiles.firstMatch.exists { page.swipeUp() }
        see(tiles.firstMatch)
        XCTAssertEqual(tiles.count, 1)

        // The app ends while the next one waits.
        try finish { [server] in await server.stop() }
        // iOS 26 can expose offscreen photo tiles while the header is still in view.
        // Scroll the item column to the file menu before opening it.
        let menu = button("add-files")
        for _ in 0..<6 where !menu.exists || !menu.isHittable { page.swipeUp() }
        press(menu)
        press(app.buttons["Choose a photo"].firstMatch)
        // The upload line precedes the tiles. The new card can push it outside the visible part of the page.
        let line = button("uploads-line")
        see(line)
        for _ in 0..<4 where !line.isHittable {
            if line.frame.midY < page.frame.midY { page.swipeDown() } else { page.swipeUp() }
        }
        press(line)
        wait("The line does not lead to the card") { self.button("discard-uploads").isHittable }
        app.terminate()
        server = try finish { try await StubInventario.start(in: world, port: port) }
        app.launchForTest()
        wait("The photo is lost") { files.names(of: "2").filter { $0 == self.photo }.count == 2 }
    }

    func testAFileOfTheServerIsAttached() throws {
        let world = StubInventario.World()
        let files = world.files
        let server = try finish { try await StubInventario.start(in: world) }
        launch(on: server.address)
        openItem("Bicycle")

        press(button("add-photo"))
        press(app.buttons["Attach existing file"].firstMatch)
        let attached = file("Frame number")
        see(attached)
        XCTAssertTrue(attached.label.contains("Already attached"), attached.label)
        XCTAssertFalse(attached.isEnabled)
        type("invoice", into: app.searchFields.matching(NSPredicate(format: "label == 'Search files'")).firstMatch)
        wait("The search finds something else") { !attached.exists }
        press(file("Invoice of the shop.pdf"))

        wait("The file is not attached") { files.names(of: "2").contains("Invoice of the shop.pdf") }
        let row = app.descendants(matching: .any).matching(identifier: "document")
            .matching(NSPredicate(format: "label BEGINSWITH 'Invoice of the shop.pdf'")).firstMatch
        for _ in 0..<6 where !row.exists { page.swipeUp() }
        see(row)
    }

    /// Losing the process while offline must not lose a photo or upload the same one twice.
    func testFiveCameraPhotosSurviveAnOfflineRelaunch() throws {
        let world = StubInventario.World()
        let files = world.files
        let first = try finish { try await StubInventario.start(in: world) }
        let port = first.port
        launch(on: first.address, ["-inventario-sample-camera", "on"])
        openItem("Bicycle")
        let original = files.names(of: "2")
        press(button("add-photo"))
        press(app.buttons["Take a photo"].firstMatch)
        for _ in 1...5 { press(button("shutter")) }
        wait("The camera did not keep all five shots") { self.app.images.matching(identifier: "shot").count == 5 }
        XCTAssertEqual(button("use-photos").label, "Use 5 photos")
        XCTAssertFalse(first.targets.contains { $0.hasPrefix("POST ") && $0.contains("/uploads/") })

        try finish { await first.stop() }
        press(button("use-photos"))
        wait("The queue did not keep five files") { self.uploads.exists && self.uploads.label.contains("5 files") }
        XCTAssertEqual(files.names(of: "2"), original)
        app.terminate()

        let server = try finish { try await StubInventario.start(in: world, port: port) }
        app.launchArguments = []
        app.launch()
        wait("Bicycle did not get five photos") { files.names(of: "2").count >= original.count + 5 }
        let photos = files.attached(to: "2").filter { $0.name == "Photo.jpg" }
        XCTAssertEqual(photos.count, 5)
        XCTAssertTrue(photos.allSatisfy { $0.type == "image/jpeg" && !$0.sum.isEmpty })
        // The fixture hashes the file bytes alone, without the changing multipart boundaries.
        XCTAssertEqual(Set(photos.map(\.sum)).count, 5)
        XCTAssertEqual(server.targets.filter { $0.hasPrefix("POST ") && $0.contains("/uploads/") }.count, 5)
    }

    private func addPhoto() {
        press(button("add-photo"))
        press(app.buttons["Choose a photo"].firstMatch)
    }

    /// What the card says.
    private var uploads: XCUIElement { app.descendants(matching: .any)["uploads-failed"].firstMatch }

    private var page: XCUIElement { app.scrollViews.containing(.any, identifier: "item-name").firstMatch }

    private func file(_ name: String) -> XCUIElement {
        app.buttons.matching(identifier: "pick-file")
            .matching(NSPredicate(format: "label BEGINSWITH %@", name)).firstMatch
    }
}
