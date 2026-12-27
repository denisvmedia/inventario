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

    private func look(marks: [ItemMark]) -> ItemLook {
        ItemLook(
            id: "1", name: "Camera", place: "Flat / Living room", assetID: "A-0003", value: nil, marks: marks,
            cover: nil, symbol: "camera"
        )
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
