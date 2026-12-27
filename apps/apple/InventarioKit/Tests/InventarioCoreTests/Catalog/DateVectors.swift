import Foundation

@testable import InventarioCore

final class DateVectors: VectorRunner {
    override static var file: String { "dates.json" }

    override static func answer(_ vector: VectorCase) throws -> VectorValue {
        guard let zone = TimeZone(identifier: try vector.text("zone")) else { throw VectorProblem("no such zone") }
        return VectorValue(Day(try vector.text("value"), in: zone)?.text)
    }
}
