import InventarioCore

final class LabelVectors: VectorRunner {
    override static var file: String { "labels.json" }

    override static func answer(_ vector: VectorCase) throws -> VectorValue {
        guard let label = try Endpoint(vector.text("server")).label(vector.text("payload")) else { return .null }
        return switch label.target {
        case .item(let id): .object(["inventory": .text(label.inventory), "item": .text(id)])
        case .area(let id): .object(["inventory": .text(label.inventory), "area": .text(id)])
        }
    }
}
