import XCTest

final class InventoryScenarioTests: ScenarioTestCase {
    // parity:S01
    func testS01AboutOpensBeforeAServerIsChosen() {
        launch()

        readAbout()
        keepPicture("S01-notices")
    }

    // parity:S02
    func testS02ThePasswordSignsIn() {
        launch()
        see(field("address"))
        keepPicture("S02-server")

        connect(to: server)
        keepPicture("S02-sign-in")
        signIn(as: Seed.owner, with: Seed.password)

        seeInventory()
        keepPicture("S02-signed-in")
    }

    // parity:S10
    func testS10SettingsLeadToAboutAndOut() {
        launch()
        connect(to: server)
        signIn(as: Seed.owner, with: Seed.password)
        seeInventory()
        openSettings()
        keepPicture("S10-settings")

        scroll(to: button("about"))
        readAbout()
        goBack()
        goBack()
        scroll(to: button("sign-out"))
        press(button("sign-out"))
        keepPicture("S10-question")
        press(button("confirm-sign-out"))

        see(field("email"))
        keepPicture("S10-signed-out")
    }
}
