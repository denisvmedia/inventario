import XCTest

final class CareScenarioTests: ScenarioTestCase {
    // parity:S08
    func testS08ActivityShowsTheLentItem() {
        launch()
        connect(to: server)
        signIn(as: Seed.owner, with: Seed.password)
        see(search)
        wait("Activity does not open") {
            self.savePasswordLater()
            if self.tab("Activity").isHittable { self.tab("Activity").tap() }
            return self.button("part-upcoming").waitForExistence(timeout: 5)
        }
        wait("Upcoming has another filter") { self.button("activity-filter").label.contains("Next 30 days") }

        press(button("part-loans"))

        wait("Loans have another filter") { self.button("activity-filter").label.contains("Open") }
        let lens = app.buttons.matching(identifier: "activity-entry")
            .matching(NSPredicate(format: "label BEGINSWITH %@", "Camera Lens")).firstMatch
        let list = app.descendants(matching: .any)["activity-list"].firstMatch
        for _ in 0..<6 where !lens.exists { list.swipeUp() }
        see(lens)
        XCTAssertTrue(lens.label.contains("Lent to Sarah Klein"), lens.label)
        keepPicture("S08-lent")
    }
}
