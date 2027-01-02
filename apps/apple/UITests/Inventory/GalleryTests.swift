import XCTest

/// Uses the same seed as the server scenarios. The camera, file viewer, members and inbox use the test
/// server with sample media and a deterministic recognition answer. Retain the server for the whole test.
final class GalleryTests: GalleryCase {
    private var sample: StubServer?

    private func owner(seeing first: String = "Bicycle") {
        orientForGallery()
        launch(on: server, as: Seed.owner, with: Seed.password)
        // Search appears before the seeded inventory has finished opening. During
        // that transition the toolbar can lose a tap on the account button.
        reach(item(first))
        see(search)
    }

    private func samples(in world: StubInventario.World = .init(), camera: Bool = false) throws {
        let stub = try finish { try await StubInventario.start(in: world) }
        sample = stub
        orientForGallery()
        launch(on: stub.address, camera ? ["-inventario-sample-camera", "on"] : [])
        seeInventory()
    }

    private func openGallerySettings() {
        let account = button("account")
        press(account)
        // On a fresh phone the Items header can ignore even a second tap. If we're still
        // on Items, use the same account button in the system toolbar on Places. Only the
        // gallery takes this route. The navigation tests still exercise the Items header.
        if !button("settings").exists, !button("open-account").waitForExistence(timeout: 5),
           search.exists, button("scan").exists, account.exists, account.isHittable,
           !button("settings").exists, !button("open-account").exists {
            let places = tab("Places")
            press(places)
            wait("The gallery could not switch to Places") { places.isSelected }
            press(account)
        }
        finishOpeningSettings()
    }

    private func settingsPage(_ name: String) {
        openGallerySettings()
        // The inventory section fits on the first screen in all three gallery sizes.
        // While Settings settles, a swipe can send those rows past the top of the list.
        if name != "members", name != "notifications" {
            reach(button("open-account"))
            scroll(to: button(name))
        }
        press(button(name))
    }

    func testStart() throws {
        let stub = try startServer(offersProvider: true)
        sample = stub
        orientForGallery()
        launch()
        scene("01-connect", showing: field("address"))
        connect(to: stub.address)
        scene("02-sign-in", showing: button("provider-oidc"))
    }

    func testItems() {
        // The first picture shows the list as a new person gets it.
        startsInGroups = true
        owner(seeing: "Bookshelf Set")
        scene("03-items", showing: button("group-area"))
        press(button("filters"))
        scene("05-filters", showing: button("apply"))
        press(app.buttons["Tiles"].firstMatch)
        press(app.switches["group-by-place"].switches.firstMatch)
        press(button("apply"))
        let bicycle = item("Bicycle")
        wait("The items are not tiles") { self.isTile(bicycle) }
        scene("04-tiles", showing: bicycle)
    }

    func testItem() throws {
        try samples()
        openItem("Camera")
        let page = app.scrollViews.containing(.any, identifier: "item-name").firstMatch
        scene("06-item", showing: app.descendants(matching: .any)["photos"].firstMatch)
        let photos = app.descendants(matching: .any).matching(identifier: "photo-tile")
        let photo = photos.element(boundBy: 1)
        page.swipeUp()
        for _ in 0..<6 where !photo.exists || !photo.isHittable { page.swipeUp() }
        scene("07-item-details", showing: photo)
        press(photo)
        see(app.descendants(matching: .any)["photo"].firstMatch)
        scene("08-photo", showing: button("share-file"))
        press(button("close-viewer"))
        let document = app.descendants(matching: .any)["document"].firstMatch
        for _ in 0..<6 where !document.exists || !document.isHittable { page.swipeUp() }
        press(document)
        scene("09-document", showing: app.staticTexts["page-number"].firstMatch)
    }

    func testCamera() throws {
        let world = StubInventario.World()
        world.forms.recognizes(#""name": {"value": "Desk lamp"}, "brand": {"value": "Glow"}"#)
        try samples(in: world, camera: true)
        press(button("scan"))
        press(button("shutter"))
        scene("10-camera", showing: app.images["shot"].firstMatch)
        press(button("use-photos"))
        wait("Recognition did not fill in the name") { self.field("form-name").value as? String == "Desk lamp" }
        scene("11-recognized", showing: field("form-name"))
    }

    func testEdit() {
        owner()
        type("Kettle\n", into: search)
        openItem("Kettle")
        press(button("edit-item"))
        scene("12-edit", showing: field("form-name"))
    }

    func testPlacesAndActivity() {
        owner()
        press(tab("Places"))
        scene("13-places", showing: button("area"))
        press(tab("Activity"))
        see(button("activity-filter"))
        wait("Upcoming has not loaded") { self.button("activity-filter").label.contains("Next 30 days") }
        scene("14-activity", showing: button("part-upcoming"))
        press(button("part-loans"))
        wait("Loans have not loaded") { self.button("activity-filter").label.contains("Open") }
        scene("15-lent", showing: button("activity-entry"))
    }

    func testFilesAndInbox() throws {
        let world = StubInventario.World()
        world.inbox.add(item: "8", "Fridge", type: "white_goods")
        try samples(in: world)
        press(tab("Files"))
        scene("16-files", showing: button("file"))
        press(tab("Inbox"))
        scene("17-inbox", showing: button("inbox-entry"))
    }

    func testSettingsAndLock() {
        owner()
        openGallerySettings()
        scene("18-settings", showing: button("open-account"))
        scroll(to: button("app-lock"))
        press(button("app-lock"))
        setPin()
        lockRightAway()
        scene("19-app-lock", showing: button("change-pin"))
        leaveAndComeBack()
        // The lock window already exists while the app switcher is fading out.
        // Wait for the keypad to be usable before capturing the screen.
        reach(button("digit-2"))
        scene("20-locked", showing: lockScreen)
        enter(Self.pin)
        seeNoLock()
    }

    func testMembers() throws {
        try samples()
        settingsPage("members")
        scene("21-members", showing: button("member-partner"))
    }

    func testReports() {
        owner()
        settingsPage("reports")
        scene("22-reports", showing: button("report-expiring"))
    }

    func testLabels() {
        owner()
        openItem("Bicycle")
        choose("Print label")
        see(app.descendants(matching: .any)["preview-single-0"].firstMatch)
        press(button("sheet-a4"))
        scene("23-labels", showing: app.descendants(matching: .any)["preview-a4-0"].firstMatch)
    }

    func testBackup() {
        owner()
        settingsPage("backups")
        press(button("make-backup"))
        scene("24-backup", showing: field("backup-description"))
    }

    func testTrash() {
        owner()
        let name = "Bicycle"
        type("\(name)\n", into: search)
        openItem(name)
        press(button("item-actions"))
        press(app.buttons["Move to Trash"].firstMatch)
        press(button("confirm-trash"))
        wait("The item is still in the list") { self.search.exists && !self.item(name).exists }
        settingsPage("trash")
        let row = app.buttons.matching(identifier: "trash-entry")
            .matching(NSPredicate(format: "label CONTAINS %@", name)).firstMatch
        scene("25-trash", showing: row)
        press(row)
        press(button("restore-selection"))
        wait("The item is still in Trash") { !row.exists && !self.button("restore-selection").exists }
    }

    func testNotifications() {
        owner()
        settingsPage("notifications")
        scene("26-notifications", showing: app.descendants(matching: .any)["email-all"].firstMatch)
    }
}
