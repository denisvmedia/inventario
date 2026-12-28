import XCTest

/// The Inbox, and the review of what the server has found on scanned files.
final class InboxTests: AppTestCase {
    private let world = StubInventario.World()
    private var server: StubServer!

    override func setUpWithError() throws {
        try super.setUpWithError()
        server = try finish { [world] in try await StubInventario.start(in: world) }
    }

    func testADraftIsFoundAgainAndDiscarded() {
        world.inbox.add(item: "8", "Fridge", type: "white_goods")
        launch(on: server.address)
        openForm()
        type("Cordless drill", into: field("form-name"))
        // It is the last row of the form, below the keyboard.
        press(button("hide-keyboard"))
        scroll(to: button("save-draft"))
        press(button("save-draft"))

        // The form leads to the Inbox, whose list and badge have the draft.
        see(entry("Cordless drill, Draft"))
        see(entry("Fridge, Needs review"))
        seeBadge("2")
        keepPicture("I01-inbox")
        press(button("reason-draft"))
        wait("The filter keeps the item") { !self.entry("Fridge").exists && self.entry("Cordless drill").exists }

        press(entry("Cordless drill"))
        wait("The form has another name") { self.field("form-name").value as? String == "Cordless drill" }
        press(button("close"))
        wait("The form stays") { !self.button("close").exists && !self.field("form-name").exists }

        discard("Cordless drill")
        see("Inbox is clear")
        // The row leaves with an animation.
        wait("The draft stays") { !self.entry("Cordless drill").exists }
        seeBadge("1")
        XCTAssertEqual(world.forms.openDrafts.count, 0)
    }

    func testTheChosenThingsBecomeDrafts() {
        world.inbox.put(StubInbox.Review(
            id: "s1", looksUntilDone: 2,
            candidates: [
                StubInbox.Candidate(id: "a", name: "Hammer"),
                StubInbox.Candidate(id: "b", name: "Drill", isChosen: false),
                StubInbox.Candidate(id: "c", name: "", isChosen: false)
            ],
            unread: [("Garden", "no_details")]
        ))
        launch(on: server.address)
        openInbox()
        // The test goes on like this, because each turn of a simulator can make it slow.
        if isPad { XCUIDevice.shared.orientation = .landscapeLeft }
        press(entry("Scanned file"))
        see(app.descendants(matching: .any)["processing"].firstMatch)

        // The page looks again by itself.
        let (hammer, drill) = (candidate("Hammer"), candidate("Drill"))
        see(hammer)
        wait("The page still waits") { !self.app.descendants(matching: .any)["processing"].firstMatch.exists }
        // After rotation the iPad can still reserve space for a keyboard.
        wait("The button is in the middle of the page") {
            let (window, button) = (self.app.windows.firstMatch.frame, self.button("main-action").frame)
            return !self.isPad || window.width > window.height && window.maxY - button.maxY < 60
        }
        XCTAssertEqual(hammer.value as? String, "1")
        XCTAssertTrue(candidate("Untitled draft").exists)
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label CONTAINS 'Garden'")).firstMatch.exists)
        keepPicture("I02-review")
        turnOn(drill)
        wait("The server does not get the choice") { self.world.inbox.review("s1")?.candidates[1].isChosen == true }

        // Another member changes their mind before the drafts are made.
        var review = world.inbox.review("s1")!
        review.candidates[0].isChosen = false
        world.inbox.put(review)
        press(button("main-action"))
        seeError("The selection has changed")
        wait("The page has the old choice") { hammer.value as? String == "0" && drill.value as? String == "1" }
        XCTAssertTrue(world.forms.openDrafts.isEmpty)

        press(button("main-action"))
        see(entry("Drill, Draft"))
        XCTAssertEqual(world.forms.openDrafts.map(\.name), ["Drill"])
    }

    func testAViewerFindsNothingToChange() {
        world.inbox.put(StubInbox.Review(id: "s1", candidates: [
            StubInbox.Candidate(id: "a", name: "Hammer"), StubInbox.Candidate(id: "b", name: "Drill", draft: "draft-9")
        ]))
        launch(on: server.address, with: StubInventario.passwordOfViewer)
        openInbox()
        press(entry("Scanned file"))

        see(app.descendants(matching: .any)["candidate"].firstMatch)
        XCTAssertFalse(app.switches.firstMatch.exists)
        XCTAssertFalse(app.buttons["candidate-draft"].exists)
        XCTAssertFalse(button("main-action").exists)
    }

    // MARK: - Steps

    private var isPad: Bool { UIDevice.current.userInterfaceIdiom == .pad }

    private func openInbox() {
        see(item("Armchair"))
        wait("The Inbox does not open") {
            self.savePasswordLater()
            if self.tab("Inbox").isHittable { self.tab("Inbox").tap() }
            return self.button("reason-").waitForExistence(timeout: 5)
        }
    }

    private func entry(_ label: String) -> XCUIElement {
        app.buttons.matching(identifier: "inbox-entry")
            .matching(NSPredicate(format: "label BEGINSWITH %@", label)).firstMatch
    }

    private func candidate(_ name: String) -> XCUIElement {
        app.switches.matching(NSPredicate(format: "label == %@", name)).firstMatch
    }

    /// The row of a switch is wide, and only its end is the switch. A busy simulator can lose a tap. The switch moves
    /// before the server answers, so another tap is only for a lost one.
    private func turnOn(_ element: XCUIElement) {
        wait("The switch does not move") {
            self.reach(element)
            element.coordinate(withNormalizedOffset: CGVector(dx: 0.95, dy: 0.5)).tap()
            let end = Date(timeIntervalSinceNow: 5)
            while element.value as? String != "1" {
                guard Date() < end else { return false }
                RunLoop.current.run(until: Date(timeIntervalSinceNow: 0.1))
            }
            return true
        }
    }

    /// A narrow iPad has the same swipe actions as a phone. Only the grid needs a long press.
    private func discard(_ name: String) {
        let (row, action) = (entry(name), button("discard-draft"))
        reach(row)
        if app.cells.containing(.button, identifier: "inbox-entry").firstMatch.exists {
            row.swipeLeft()
        } else {
            row.press(forDuration: 1.2)
        }
        press(action)
        press(button("confirm-discard"))
    }

    /// The row with the tabs of an iPad keeps its badges to itself.
    private func seeBadge(_ number: String) {
        guard app.tabBars.firstMatch.exists else { return }
        wait("The badge is not \(number)") {
            let tab = self.tab("Inbox")
            return tab.exists && "\(tab.label) \(tab.value ?? "")".contains(number)
        }
    }
}
