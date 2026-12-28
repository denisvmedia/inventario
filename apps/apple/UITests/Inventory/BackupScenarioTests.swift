import XCTest

/// Both flows run as the owner against the seeded server.
final class BackupScenarioTests: ScenarioTestCase {
    func testMakeABackupAndTryARestore() {
        owner()
        settingsPage("backups")
        press(button("make-backup"))
        see(field("backup-description"))
        keepPicture("K01-new-backup")
        press(button("main-action"))
        let ready = button("finished-backup")
        XCTAssertTrue(ready.waitForExistence(timeout: 90))
        keepPicture("K02-backups")
        press(ready)
        press(button("restore-backup"))
        let trial = app.switches["restore-trial"].firstMatch
        see(trial)
        XCTAssertEqual(trial.value as? String, "1")
        keepPicture("K03-restore")
        press(button("main-action"))
        let result = app.descendants(matching: .any)["restore-result"].firstMatch
        XCTAssertTrue(result.waitForExistence(timeout: 90))
        XCTAssertTrue(result.label.contains("Trial run"), result.label)
        XCTAssertTrue(result.label.contains("Ready"), result.label)
        keepPicture("K04-history")
    }

    func testATrashedItemReturnsToTheInventory() {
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
        see(row)
        XCTAssertTrue(row.label.contains("Kept until"), row.label)
        keepPicture("K05-trash")
        press(row)
        press(button("restore-selection"))
        wait("The item is still in Trash") { !row.exists && !self.button("restore-selection").exists }
        goBack()
        // The item list uses its own header. Once Settings closes, there is no navigation bar to query.
        see(button("open-account"))
        press(app.navigationBars.buttons.firstMatch)
        see(item(name))
    }

    private func owner() {
        launch()
        connect(to: server)
        signIn(as: Seed.owner, with: Seed.password)
        see(search)
    }

    private func settingsPage(_ name: String) {
        openSettings()
        scroll(to: button(name))
        press(button(name))
    }
}
