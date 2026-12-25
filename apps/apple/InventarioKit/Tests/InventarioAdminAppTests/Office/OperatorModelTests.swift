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

    @Test(arguments: OperatorRole.allCases)
    func theRoleIsKnownWhenTheServerHasNamedIt(role: OperatorRole) async {
        let server = Server(.success(profile(role)))
        let model = OperatorModel(server.answer)
        #expect(model.stage == .loading)
        #expect(model.role == nil)

        await model.load()
        #expect(model.stage == .loaded(profile(role)))
        #expect(model.role == role)

        await model.load()
        #expect(server.questions == 1)
    }

    @Test
    func aFailureLeavesTheRoleOpenAndCanBeTriedAgain() async {
        let model = OperatorModel(Server(.failure(Failure.network), .success(profile(.supportAgent))).answer)

        await model.load()
        #expect(model.stage == .failed(.network))
        #expect(model.role == nil)

        await model.load()
        #expect(model.role == .supportAgent)
    }

    @Test
    func anUnknownRoleIsNoRoleAndCanBeAskedForAgain() async {
        let model = OperatorModel(Server(.success(profile(nil)), .success(profile(.platformAdmin))).answer)

        await model.load()
        #expect(model.stage == .loaded(profile(nil)))
        #expect(model.role == nil)

        await model.load()
        #expect(model.role == .platformAdmin)
    }

    /// The request is canceled when its view goes or its session is over.
    @Test
    func aCanceledRequestIsNoFailure() async {
        let model = OperatorModel(Server(.failure(CancellationError()), .success(profile(.platformAdmin))).answer)

        await model.load()
        #expect(model.stage == .loading)

        await model.load()
        #expect(model.role == .platformAdmin)
    }
}
