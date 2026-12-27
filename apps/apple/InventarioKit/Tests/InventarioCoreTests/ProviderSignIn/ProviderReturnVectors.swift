@testable import InventarioCore

final class ProviderReturnVectors: VectorRunner {
    override static var file: String { "oauth-return.json" }

    override static func answer(_ vector: VectorCase) throws -> VectorValue {
        let address = try vector.text("address").replacing("{app}", with: ProviderReturn.scheme)
        // A case without a server holds for every one.
        let server = try Endpoint(vector.has("server") ? vector.text("server") : "https://home.example")
        return switch ProviderReturn(address, state: try vector.text("state"), server: server) {
        case .grant(let grant): .object(["grant": .text(grant.value)])
        case .failure(let failure): .object(["failure": .text(FailureVectors.name(failure))])
        case nil: .null
        }
    }
}
