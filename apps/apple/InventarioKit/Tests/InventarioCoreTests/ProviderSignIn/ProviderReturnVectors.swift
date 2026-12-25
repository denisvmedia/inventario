@testable import InventarioCore

final class ProviderReturnVectors: VectorRunner {
    override static var file: String { "oauth-return.json" }

    override static func answer(_ vector: VectorCase) throws -> VectorValue {
        let address = try vector.text("address").replacing("{app}", with: ProviderReturn.scheme)
        return switch ProviderReturn(address, state: try vector.text("state")) {
        case .grant(let grant): .object(["grant": .text(grant.value)])
        case .failure(let failure): .object(["failure": .text(FailureVectors.name(failure))])
        case nil: .null
        }
    }
}
