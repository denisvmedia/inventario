import InventarioCore

final class InvitationVectors: VectorRunner {
    override static var file: String { "invitations.json" }

    override static func answer(_ vector: VectorCase) throws -> VectorValue {
        VectorValue(try Endpoint(vector.text("server")).invitation(vector.text("value")))
    }
}
