import SwiftUI
import Testing
import UIKit

@testable import InventarioApp
@testable import InventarioCore

/// Runs inside the app, because only there texts have their real widths.
@MainActor
struct ItemRowTests {
    private func height(of look: ItemLook, width: CGFloat) -> CGFloat {
        let row = ItemRow(look: look).environment(\.dynamicTypeSize, .large)
        return UIHostingController(rootView: row).sizeThatFits(in: CGSize(width: width, height: 1000)).height
    }

    private func look(marks: [ItemMark], name: String = "Camera", place: String = "Flat / Living room") -> ItemLook {
        ItemLook(
            id: "1", name: name, place: place, assetID: "A-0003", value: nil, marks: marks,
            cover: nil, symbol: "camera"
        )
    }

    @Test(arguments: [DynamicTypeSize.large, .accessibility5])
    func aTileGrowsWithTheWholeName(size: DynamicTypeSize) {
        func height(_ name: String, place: String = "Flat") -> CGFloat {
            let tile = ItemTile(look: look(marks: [], name: name, place: place)).environment(\.dynamicTypeSize, size)
            return UIHostingController(rootView: tile).sizeThatFits(in: CGSize(width: 150, height: 3000)).height
        }
        let short = height("Camera")
        let longer = height("Camera with a wide lens and a bag for both of them")
        #expect(longer > short)
        #expect(height("Camera", place: "Flat / Living room / Cabinet by the window") > short)
        #expect(height("Camera with a wide lens and a bag for both of them and two more lenses") > longer)
    }

    @Test(arguments: [DynamicTypeSize.large, .accessibility5])
    func aCardAndARowGrowWithTheWholeName(size: DynamicTypeSize) {
        let card = CardSize(scale: size.isAccessibilitySize ? 3 : 1)
        func heights(_ name: String) -> (card: CGFloat, row: CGFloat) {
            let item = look(marks: [ItemMark(text: WarrantyState.expired.label, isWarning: true)], name: name)
            let wide = ItemCard(look: item, size: card).environment(\.dynamicTypeSize, size)
            let narrow = ItemRow(look: item).environment(\.dynamicTypeSize, size)
            let limit = CGSize(width: card.width, height: 6000)
            return (
                UIHostingController(rootView: wide).sizeThatFits(in: limit).height,
                UIHostingController(rootView: narrow).sizeThatFits(in: limit).height
            )
        }
        let short = heights("Camera")
        let long = heights(String(repeating: "Camera with a wide lens and bag ", count: 4))
        #expect(long.card > short.card, "Card heights: \(long.card), \(short.card)")
        #expect(long.row > short.row, "Row heights: \(long.row), \(short.row)")
    }

    /// Most names fit into the square. In large text the tile gets higher, and the picture keeps its share.
    @Test
    func aLargeTileIsASquareUntilItsTextNeedsMore() {
        func height(_ name: String, _ size: DynamicTypeSize = .large) -> CGFloat {
            let tile = ItemSquare(look: look(marks: [], name: name)).environment(\.dynamicTypeSize, size)
            return UIHostingController(rootView: tile).sizeThatFits(in: CGSize(width: 260, height: 3000)).height
        }
        let long = "Camera with a wide lens and a bag for both of them and two more lenses"
        #expect(height("Camera") == 260)
        #expect(height(long) == 260)
        #expect(height(String(repeating: long, count: 4)) > 260)
        #expect(height(long, .accessibility5) > 390)
    }

    /// A place becomes shorter, but an asset ID says nothing without its end.
    @Test
    func aMarkMovesBelowBeforeItCutsTheAssetID() {
        let marked = look(marks: [ItemMark(text: WarrantyState.expired.label, isWarning: true)])
        #expect(height(of: marked, width: 370) == ItemRow.height)
        #expect(height(of: marked, width: 260) > ItemRow.height)
        #expect(height(of: look(marks: []), width: 260) == ItemRow.height)
    }
}
