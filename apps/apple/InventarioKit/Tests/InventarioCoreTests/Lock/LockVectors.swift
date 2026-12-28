import Foundation

@testable import InventarioCore

final class LockVectors: VectorRunner {
    override static var file: String { "lock.json" }

    override static func answer(_ vector: VectorCase) throws -> VectorValue {
        switch vector.rule {
        case "digits":
            return .object([
                "shortest": number(LockRules.length.lowerBound), "longest": number(LockRules.length.upperBound)
            ])
        case "delays":
            return .list(LockRules.delays.map(number))
        case "easy":
            return .flag(LockRules.isEasy(try vector.text("pin")))
        case "wait":
            return number(Int(LockRules.wait(after: try whole("misses", in: vector)) / .milliseconds(1)))
        case "locks":
            let away = Duration.milliseconds(try whole("awayMilliseconds", in: vector))
            return .flag(LockRules.locks(after: away, minutes: try whole("minutes", in: vector)))
        default:
            throw vector.unknownRule
        }
    }

    private static func number(_ value: Int) -> VectorValue { .number(Decimal(value)) }

    private static func whole(_ name: String, in vector: VectorCase) throws -> Int {
        NSDecimalNumber(decimal: try vector.number(name)).intValue
    }
}
