import Foundation
import Testing

@testable import InventarioApp
@testable import InventarioCore

struct TypeEditorTests {
    @Test
    func allServerIconsHaveSymbolsAndAnUnknownIconComesFirst() {
        let keys = """
        package laptop smartphone tv camera headphones gamepad-2 watch refrigerator washing-machine cooking-pot wine
        armchair sofa bed lamp sprout wrench hammer drill car bike sailboat plane tent dumbbell shirt gem glasses
        book-open music disc-3 guitar palette coins stamp layers toy-brick baby paw-print briefcase gift
        """.split(whereSeparator: \.isWhitespace).map(String.init)
        #expect(TypeEditor.symbols(including: "laptop").map(\.key) == keys)
        #expect(TypeEditor.symbols(including: "old").map(\.key) == ["old"] + keys)
        #expect(TypeEditor.symbols(including: nil).count == 42)
    }

    @Test
    func theConfirmationNamesBothTheSellerAndTheCount() {
        let text = String(localized: .Organize.deleteSellerConfirmation("Ace", count: 21))
        #expect(text.contains("Ace"))
        #expect(text.contains("21"))
    }
}
