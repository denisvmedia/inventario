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

        see(Seed.ownerName)
        keepPicture("S02-signed-in")
    }
}
