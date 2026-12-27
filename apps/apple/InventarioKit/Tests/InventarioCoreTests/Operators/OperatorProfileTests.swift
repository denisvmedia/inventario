import Foundation
import Testing

@testable import InventarioCore

struct OperatorProfileTests {
    private func profile(_ role: String, _ more: String = #""mfa_enforced": true"#) throws -> OperatorProfile {
        let answer = #"{"id": "op", "email": "ops@example.org", "name": "Operator", "role": "\#(role)", \#(more)}"#
        return try OperatorProfile(JSONValue(json: Data(answer.utf8)))
    }

    @Test(arguments: [("platform_admin", OperatorRole.platformAdmin), ("support_agent", .supportAgent)])
    func theServerNamesTheRole(name: String, role: OperatorRole) throws {
        #expect(try profile(name).role == role)
    }

    /// Neither the least nor the most a person may do is a good guess.
    @Test(arguments: ["auditor", "PLATFORM_ADMIN", "admin"])
    func aRoleThatThisVersionDoesNotKnowIsNoRole(name: String) throws {
        let profile = try profile(name)
        #expect(profile.role == nil)
        #expect(profile.needsSecondStep)
    }

    @Test
    func anAnswerWithoutARoleOrTheSecondStepIsAMistake() throws {
        #expect(throws: Failure.unexpected) { try profile("") }
        #expect(throws: Failure.unexpected) { try profile("support_agent", #""mfa_enforced": null"#) }
    }

    @Test
    func theLastSignInIsOptional() throws {
        #expect(try profile("support_agent", #""mfa_enforced": false"#) == OperatorProfile(
            role: .supportAgent, needsSecondStep: false, lastSignIn: nil
        ))
        let signIn = #""mfa_enforced": false, "last_login_at": "2026-12-24T10:15:00Z""#
        #expect(try profile("support_agent", signIn).lastSignIn == Date(timeIntervalSince1970: 1_798_107_300))
    }

    @Test
    func theProfileComesFromTheBackOffice() async throws {
        let server = try await StubServer { _ in .json(#"{"role": "platform_admin", "mfa_enforced": true}"#) }
        let connection = try Connection.sample(server, on: .operator)

        #expect(try await connection.operatorProfile().role == .platformAdmin)
        #expect(server.targets == ["GET /api/v1/backoffice/auth/me"])
        #expect(try server.sent(0)["Authorization"] == "Bearer access-A")
    }
}
