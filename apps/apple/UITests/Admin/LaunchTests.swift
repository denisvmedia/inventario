import XCTest

final class LaunchTests: AppTestCase {
    func testAsksForAServerFirst() throws {
        let server = try startServer()
        launch()

        see("Connect to a server")
        type(server.address, into: field("address"))
        press(button("main-action"))

        see(server.address)
    }
}
