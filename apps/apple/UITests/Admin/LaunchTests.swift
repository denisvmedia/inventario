import XCTest

final class LaunchTests: AppTestCase {
    func testAsksForAServerFirst() async throws {
        let server = try await StubInventario.start()
        launch()

        see("Connect to a server")
        type(server.address, into: field("address"))
        press(button("main-action"))

        see(server.address)
    }
}
