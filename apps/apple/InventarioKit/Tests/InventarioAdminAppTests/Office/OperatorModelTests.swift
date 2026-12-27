import Foundation
import InventarioCore
import Testing

@testable import InventarioAdminApp

@Suite(.timeLimit(.minutes(1)))
struct OperatorModelTests {
    /// Gives one answer after the other.
    private final class Server {
        private var answers: [Result<OperatorProfile, any Error>]
        private(set) var questions = 0

        init(_ answers: Result<OperatorProfile, any Error>...) { self.answers = answers }

        func answer() async throws -> OperatorProfile {
            questions += 1
            return try answers.removeFirst().get()
        }
    }

    private func profile(_ role: OperatorRole?) -> OperatorProfile {
        OperatorProfile(role: role, needsSecondStep: true, lastSignIn: nil)
    }

    private func model(_ role: String, _ server: Server) -> OperatorModel {
        OperatorModel(Account(id: "1", name: "Operator", email: "ops@example.org", role: role), server.answer)
    }

    @Test(arguments: ["auditor", "", "platform_admin", "support_agent"], OperatorRole.allCases)
    func theProfileCorrectsTheRoleOfTheSignIn(first: String, last: OperatorRole) async {
        let server = Server(.success(profile(last)))
        let model = model(first, server)
        #expect(model.stage == .loading)
        #expect(model.role == OperatorRole(rawValue: first))

        await model.load()
        #expect(model.stage == .loaded(profile(last)))
        #expect(model.role == last)

        await model.load()
        #expect(server.questions == 1)
    }

    @Test(arguments: [("auditor", nil), ("support_agent", OperatorRole.supportAgent)])
    func aFailureChangesNoRoleAndCanBeTriedAgain(name: String, role: OperatorRole?) async {
        let model = model(name, Server(.failure(Failure.network), .success(profile(.supportAgent))))

        await model.load()
        #expect(model.stage == .failed(.network))
        #expect(model.role == role)

        await model.load()
        #expect(model.stage == .loaded(profile(.supportAgent)))
        #expect(model.role == .supportAgent)
    }

    @Test
    func anUnknownRoleIsNoRoleAndCanBeAskedForAgain() async {
        let model = model("platform_admin", Server(.success(profile(nil)), .success(profile(.platformAdmin))))

        await model.load()
        #expect(model.stage == .loaded(profile(nil)))
        #expect(model.role == nil)

        await model.load()
        #expect(model.role == .platformAdmin)
    }

    /// The request is canceled when its view goes or its session is over.
    @Test
    func aCanceledRequestIsNoFailure() async {
        let model = model("auditor", Server(.failure(CancellationError()), .success(profile(.platformAdmin))))

        await model.load()
        #expect(model.stage == .loading)

        await model.load()
        #expect(model.role == .platformAdmin)
    }
}
