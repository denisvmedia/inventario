@testable import InventarioCore

final class CSVVectors: VectorRunner {
    override static var file: String { "csv.json" }

    override static func answer(_ vector: VectorCase) throws -> VectorValue {
        switch vector.rule {
        case "columns": return .text(InsuranceCSV.columns)
        case "cell": return .text(InsuranceCSV.cell(try vector.text("text")))
        case "row":
            var attributes = try vector.value("item").json.object
            attributes["area_id"] = "area"
            let row: JSONValue = ["id": "item", "attributes": .object(attributes)]
            let value = try InsuranceCSV.row(
                row, places: ["area": vector.text("place")], currency: vector.text("currency")
            )
            return .text(value)
        default: throw VectorProblem("Unknown CSV rule")
        }
    }
}
