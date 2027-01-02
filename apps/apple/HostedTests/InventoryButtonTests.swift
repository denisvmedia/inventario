import SwiftUI
import Testing
import UIKit

@testable import InventarioApp
@testable import InventarioCore

/// The audit of a page cannot measure the name in the header of the sidebar.
@MainActor
struct InventoryButtonTests {
    private func home(named name: String) async throws -> Home {
        let device = Device()
        let home = try await device.home(StubInventories(.sample(name)))
        await home.load()
        return home
    }

    private func size(
        of home: Home, _ size: DynamicTypeSize, in width: CGFloat = .greatestFiniteMagnitude
    ) -> CGSize {
        let button = InventoryButton().environment(home).environment(\.dynamicTypeSize, size)
        return UIHostingController(rootView: button).sizeThatFits(in: CGSize(width: width, height: 200))
    }

    @Test
    func theNameGrowsWithTheText() async throws {
        let home = try await home(named: "Home")
        let widths = [DynamicTypeSize.small, .large, .xxxLarge, .accessibility1].map { size(of: home, $0).width }
        #expect(widths == widths.sorted() && Set(widths).count == widths.count, "\(widths)")
        // It is in the row of the tabs, which has one height.
        #expect(size(of: home, .accessibility5).height == BarSize.button)
    }

    /// The tabs of an upright iPad leave about 100 points in Russian.
    @Test
    func aLongNameStaysInItsRoom() async throws {
        let home = try await home(named: "The house by the lake and its garden")
        #expect(size(of: home, .large, in: 110).width <= 110)
        #expect(size(of: home, .large, in: 110).height == BarSize.button)
    }
}
