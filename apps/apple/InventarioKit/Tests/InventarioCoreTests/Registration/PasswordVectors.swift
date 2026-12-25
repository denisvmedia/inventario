import Foundation
import InventarioCore

final class PasswordVectors: VectorRunner {
    override static var file: String { "passwords.json" }

    override static func answer(_ vector: VectorCase) throws -> VectorValue {
        let times = NSDecimalNumber(decimal: try vector.number("times")).intValue
        let password = String(repeating: try vector.text("text"), count: times)
        return VectorValue(NewPassword.problem(password).map(FailureVectors.name))
    }
}
