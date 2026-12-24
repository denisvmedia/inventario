@testable import InventarioCore

/// Operations that only the tests call. The contract test covers those of the app.
enum Things {
    static let list = operation(.get, "/things")
    static let one = operation(.get, "/g/{groupSlug}/things/{thingID}")
    static let create = operation(.post, "/things")
    static let file = operation(.get, "/files/download/files/{fileID}")
    static let export = operation(.get, "/data-exports/{id}")

    static func operation(_ method: HTTPMethod, _ path: String) -> APIOperation {
        // swiftlint:disable:next api_operation_outside_operations
        APIOperation(method, path)
    }
}
