import SwiftUI
import Testing
import UIKit

@testable import InventarioApp
@testable import InventarioCore

extension ItemListTests {
    /// The first item in sight stays in sight when the list gets another form, and when its items get another order.
    @Test(arguments: [CGSize(width: 390, height: 800), CGSize(width: 834, height: 1112)])
    func aListInGroupsKeepsItsPlace(size: CGSize) async throws {
        defer { close() }
        UserDefaults.standard.removeObject(forKey: ItemList.keyOfGroups)
        let areas = ["a", "b", "c"]
        let places = PlaceOrder(
            locations: [.init(id: "one", name: "One", icon: "", description: "", address: "")],
            areas: areas.map { Area(id: $0, location: "one", name: $0, icon: "") }
        )
        let list = list((0..<240).map { .sample("test-\($0)", area: areas[$0 % 3]) }, places: places)
        try await show(list, size)
        #expect(list.isInGroups)
        #expect(list.rows?.count == 240)
        try await scroll(by: 9000)
        try await settle(list)
        let first = try #require(list.place.first(of: list.rows ?? []))
        #expect(try #require(list.rows?.firstIndex { $0.id == first }) > 60)

        for shape in [ListShape.list, .tiles] {
            for key in [ListShape.key, ListShape.keyInWideWindow] {
                UserDefaults.standard.set(shape.rawValue, forKey: key)
            }
            // A busy machine needs a moment for the new form.
            try await wait("\(shape): \(first) is out of sight") { list.place.sight.items.contains(first) }
            try await settle(list)
            #expect(list.place.sight.shown.contains(first), "\(shape)")
        }
        for isGrouped in [false, true] {
            UserDefaults.standard.set(isGrouped, forKey: ItemList.keyOfGroups)
            try await wait("the groups stay") { list.isInGroups == isGrouped }
            try await wait("\(first) is out of sight, in groups: \(isGrouped)") {
                list.place.sight.items.contains(first)
            }
            try await settle(list)
            #expect(list.place.sight.shown.contains(first), "in groups: \(isGrouped)")
        }
    }
}
