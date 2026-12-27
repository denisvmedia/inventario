import Foundation
import Testing
import UIKit

@testable import InventarioApp
@testable import InventarioCore

struct ItemLookTests {
    private let today = Day("2026-06-15")!

    private func workspace(locations: Int = 2, role: Role = .owner) async throws -> Workspace {
        let service = StubInventories()
        service.change {
            $0.locations = .success(
                [("flat", "Flat"), ("cabin", "Cabin")].prefix(locations).map {
                    Location(id: $0, name: $1, icon: "", description: "", address: "")
                }
            )
            $0.areas = .success([Area(id: "kitchen", location: "flat", name: "Kitchen", icon: "")])
        }
        let active = try await Connections.Active.sample()
        let workspace = Workspace(
            .sample("home", role: role), among: [], active: active, owner: try #require(active.owner), service: service
        )
        await workspace.loadLists()
        return workspace
    }

    // MARK: - The marks

    @Test
    func theMostUrgentMarkIsFirst() {
        let item = ListedItem.sample("1", status: .lost)
        let marks = ItemMark.of(item, ItemActivity(isLent: true, isInService: true), today: today)
        #expect(marks.map(\.text.key) == ["status_lost", "lent_out", "in_service"])
    }

    @Test(arguments: [("2026-06-14", "warranty_expired"), ("2026-06-20", "warranty_expiring"), ("2027-06-20", nil)])
    func aWarrantyIsAMarkWhenItNeedsAttention(expiry: String, key: String?) {
        let marks = ItemMark.of(.sample("1", warranty: expiry), nil, today: today)
        #expect(marks.map(\.text.key) == [key].compactMap(\.self))
        #expect(marks.map(\.isWarning) == marks.map { _ in true })
    }

    @Test
    func anItemInUseHasNoMark() {
        #expect(ItemMark.of(.sample("1"), ItemActivity(isLent: false, isInService: false), today: today).isEmpty)
    }

    // MARK: - The texts

    @Test
    func thePlaceNamesTheLocationWhenThereAreSeveral() async throws {
        let item = ListedItem.sample("1", area: "kitchen")
        let (several, one) = (try await workspace(), try await workspace(locations: 1))
        #expect(ItemLooks(several).look(of: item).place == "Flat / Kitchen")
        #expect(ItemLooks(one).look(of: item).place == "Kitchen")
    }

    @Test
    func aListOfAPlaceDoesNotRepeatIt() async throws {
        let workspace = try await workspace()
        let item = ListedItem.sample("1", area: "kitchen")
        #expect(ItemLooks(workspace, start: CatalogQuery { $0.area = "kitchen" }).look(of: item).place == nil)
        let inLocation = ItemLooks(workspace, start: CatalogQuery { $0.location = "flat" })
        #expect(inLocation.look(of: item).place == "Kitchen")
    }

    @Test
    func anItemWithoutAPlaceSaysSo() async throws {
        let look = ItemLooks(try await workspace()).look(of: .sample("1"))
        #expect(look.place == String(localized: .Items.unassigned))
    }

    @Test
    func theValueIsInTheCurrencyOfTheInventory() async throws {
        let looks = ItemLooks(try await workspace())
        #expect(looks.look(of: .sample("1", value: 1200)).value == Decimal(1200).money(in: "EUR"))
        #expect(looks.look(of: .sample("1", value: 0)).value == nil)
        #expect(looks.look(of: .sample("1")).value == nil)
    }

    @Test
    func voiceOverSaysTheNameFirst() async throws {
        let looks = ItemLooks(try await workspace(), today: today)
        let look = looks.look(of: .sample("1", area: "kitchen", status: .sold))
        #expect(look.spoken == "Item 1, Flat / Kitchen, A-1, \(String(localized: .Items.statusSold))")
    }

    // MARK: - The symbols

    @Test
    func everySymbolExists() {
        let own = ItemType.symbols.map(\.value)
        let usual = ["white_goods", "electronics", "equipment", "furniture", "clothes", "other"]
        for name in own + usual.map(ItemType.symbol(of:)) { #expect(UIImage(systemName: name) != nil, "\(name)") }
    }
}
