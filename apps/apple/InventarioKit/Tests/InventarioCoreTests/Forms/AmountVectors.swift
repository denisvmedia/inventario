import Foundation

@testable import InventarioCore

final class AmountVectors: VectorRunner {
    override static var file: String { "amounts.json" }

    override static func answer(_ vector: VectorCase) throws -> VectorValue {
        let text = try vector.text("text")
        switch vector.rule {
        case "":
            return VectorValue(text.isBlank ? "" : Amount(text)?.sent)
        case "draft":
            return .object([
                "fits": .flag(text.isBlank || Amount(text, isDrafted: true) != nil),
                "saved": .text(text.asNumber(isDrafted: true))
            ])
        default:
            throw vector.unknownRule
        }
    }
}
