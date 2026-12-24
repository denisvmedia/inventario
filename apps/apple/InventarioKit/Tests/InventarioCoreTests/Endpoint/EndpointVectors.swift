@testable import InventarioCore

final class EndpointVectors: VectorRunner {
    override static var file: String { "endpoint.json" }

    override static func answer(_ vector: VectorCase) throws -> VectorValue {
        let address = try vector.text("address")
        switch vector.rule {
        case "api":
            let isDebug = try vector.flag("allowLocalHttp")
            return VectorValue((try? Endpoint(address, allowsLocalHTTP: isDebug))?.address)
        case "label":
            return .text(try Endpoint(address, allowsLocalHTTP: vector.flag("allowLocalHttp")).label)
        case "web":
            return .text(try Endpoint(address, allowsLocalHTTP: false).site(vector.texts("path")).absoluteString)
        default:
            throw vector.unknownRule
        }
    }
}
