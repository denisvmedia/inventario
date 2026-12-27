import Testing

@testable import InventarioApp

struct NetworkWatchTests {
    @Test
    func aNetworkThatWasGoneReturns() {
        let status = LastStatus()

        #expect([true, false, false, true, true].map(status.isReturn) == [false, false, false, true, false])
    }

    @Test
    func anotherNetworkWithoutAGapIsAReturn() {
        let status = LastStatus()
        // The device has no way to anywhere while it has no network.
        let routes = [["cellular"], ["cellular"], ["wifi", "cellular"], ["wifi", "cellular"], [], ["wifi"], ["wifi"]]

        #expect(
            routes.map { status.isReturn(!$0.isEmpty, by: $0) } == [false, false, true, false, false, true, false]
        )
    }
}
