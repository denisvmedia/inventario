import InventarioCore

final class WarrantyVectors: VectorRunner {
    override static var file: String { "warranty.json" }

    override static func answer(_ vector: VectorCase) throws -> VectorValue {
        guard let today = Day(try vector.text("today")) else { throw VectorProblem("today is no day") }
        switch vector.rule {
        case "state":
            let state = WarrantyState(
                expiry: Day(try vector.text("expires")), status: ItemStatus(rawValue: try vector.text("status")),
                isDraft: try vector.flag("draft"), today: today
            )
            return VectorValue(state?.rawValue)
        case "overdue":
            return .flag(Day(try vector.text("date")).map { $0 < today } ?? false)
        default:
            throw vector.unknownRule
        }
    }
}
