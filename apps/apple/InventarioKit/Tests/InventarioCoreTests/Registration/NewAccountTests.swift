import Foundation
import Testing

@testable import InventarioCore

@Suite(.timeLimit(.minutes(1)))
struct NewAccountTests {
    private let account = NewAccount(
        name: " Person ", email: " person@example.org ", password: Secret(" Pass word 1 "), invitation: "token"
    )

    @Test
    func theServerGetsTheFieldsOfTheForm() async throws {
        let server = try await StubServer { _ in .json(#"{"status": "active", "message": "Welcome"}"#) }

        let status = try await Connection.sample(server, session: nil).register(account)

        #expect(status == .active)
        #expect(server.targets == ["POST /api/v1/register"])
        #expect(try JSONValue(json: server.requests[0].body) == [
            "name": "Person", "email": "person@example.org", "password": " Pass word 1 ", "invite_token": "token"
        ])
    }

    @Test
    func anAccountWithoutAnInvitationNamesNone() async throws {
        let server = try await StubServer()
        let account = NewAccount(name: "Person", email: "person@example.org", password: Secret("Password1"))

        _ = try await Connection.sample(server, session: nil).register(account)

        #expect(try JSONValue(json: server.requests[0].body)["invite_token"].isNull)
        #expect(!server.requests[0].text.contains("invite_token"))
    }

    @Test(arguments: [
        (#"{"status": "active"}"#, NewAccount.Status.active),
        (#"{"status": "approval_required"}"#, .needsApproval),
        (#"{"status": "verification_required"}"#, .needsEmail),
        (#"{"status": "something new"}"#, .needsEmail),
        ("{}", .needsEmail)
    ])
    func theAnswerSaysWhatTheAccountWaitsFor(answer: String, status: NewAccount.Status) async throws {
        let server = try await StubServer { _ in .json(answer) }

        #expect(try await Connection.sample(server, session: nil).register(account) == status)
    }

    @Test(arguments: [
        (403, "Registrations are currently closed", Failure.registrationClosed),
        (400, #"{"errors": [{"code": "validation_password_common"}]}"#, .passwordCommon),
        (400, "Name is too long", .invalidFields)
    ])
    func aRefusalSaysWhy(status: Int, answer: String, failure: Failure) async throws {
        let server = try await StubServer { _ in .status(status, answer) }

        await #expect(throws: failure) {
            try await Connection.sample(server, session: nil).register(account)
        }
    }

    @Test
    func aPasswordResetNamesOnlyTheAddress() async throws {
        let server = try await StubServer { _ in .json(#"{"message": "Sent"}"#) }

        try await Connection.sample(server, session: nil).requestPasswordReset(for: " person@example.org ")

        #expect(server.targets == ["POST /api/v1/forgot-password"])
        #expect(server.requests[0].text == #"{"email":"person@example.org"}"#)
    }

    @Test
    func aNewAccountKeepsItsContentToItself() {
        #expect("\(account)" == "NewAccount")
        #expect(Mirror(reflecting: account).children.isEmpty)
    }
}
