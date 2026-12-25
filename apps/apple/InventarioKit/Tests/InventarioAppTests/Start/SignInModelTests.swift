import InventarioCore
import Synchronization
import Testing

@testable import InventarioApp

@Suite(.timeLimit(.minutes(1)))
struct SignInModelTests {
    private nonisolated enum Call: Equatable {
        case login(String, Secret)
        case verify(Secret, Secret, Bool)
    }

    private nonisolated final class Server: SignInService {
        private let state: Mutex<(answers: [Result<SignInResult, Failure>], calls: [Call])>

        init(_ answers: Result<SignInResult, Failure>...) {
            state = Mutex((answers, []))
        }

        var calls: [Call] { state.withLock { $0.calls } }

        func login(email: String, password: Secret) async throws -> SignInResult {
            try answer(to: .login(email, password))
        }

        func verify(_ token: Secret, code: Secret, isBackup: Bool) async throws -> SignInResult {
            try answer(to: .verify(token, code, isBackup))
        }

        private func answer(to call: Call) throws -> SignInResult {
            try state.withLock { state in
                state.calls.append(call)
                return try state.answers.removeFirst().get()
            }
        }
    }

    private let signedIn = SignInResult.signedIn(Account(id: "1", name: "Person", email: "person@example.org"))
    private let needsCode = SignInResult.needsCode(Secret("token"))

    private func inSecondStep(_ answers: Result<SignInResult, Failure>...) async -> (SignInModel, Server) {
        let server = Server(.success(needsCode), answers[0], answers.count > 1 ? answers[1] : answers[0])
        let model = SignInModel(server)
        (model.email, model.password) = ("person@example.org", "Password1")
        model.signIn()
        await model.work?.value
        return (model, server)
    }

    @Test
    func theEmailLosesItsSpacesAndThePasswordDoesNot() async {
        let server = Server(.success(signedIn))
        let model = SignInModel(server)
        #expect(!model.canSignIn)
        (model.email, model.password) = (" person@example.org ", " Pass word ")

        model.signIn()
        #expect(model.isBusy)
        model.signIn()
        await model.work?.value

        #expect(server.calls == [.login("person@example.org", Secret(" Pass word "))])
        #expect(model.password.isEmpty)
        #expect(!model.isBusy)
        #expect(!model.needsCode)
    }

    @Test
    func aRefusedPasswordIsCleared() async {
        let model = SignInModel(Server(.failure(.credentials)))
        (model.email, model.password) = ("person@example.org", "wrong")

        model.signIn()
        await model.work?.value

        #expect(model.failure == .credentials)
        #expect(model.password.isEmpty)
        #expect(model.email == "person@example.org")
    }

    @Test
    func aRefusalIsAboutTheEmailThatWasSent() async {
        let model = SignInModel(Server(.failure(.operatorTwoStep)))
        (model.email, model.password) = ("person@example.org", "Password1")
        model.signIn()
        await model.work?.value

        model.password = "P"
        model.email = "person@example.org"
        #expect(model.failure == .operatorTwoStep)

        model.email = "other@example.org"
        #expect(model.failure == nil)
    }

    @Test(arguments: [Result<SignInResult, Failure>.failure(.operatorTwoStep), .success(.needsCode(Secret("token")))])
    func theAnswerIsAboutTheAccountOnTheScreen(answer: Result<SignInResult, Failure>) async {
        let server = Server(answer)
        let model = SignInModel(server)
        (model.email, model.password) = ("person@example.org", "Password1")
        model.signIn()

        (model.email, model.password) = ("other@example.org", "Password2")
        #expect(model.email == "person@example.org")
        #expect(model.password == "Password1")
        await model.work?.value

        #expect(server.calls == [.login("person@example.org", Secret("Password1"))])
        #expect(model.email == "person@example.org")
        #expect(model.failure != nil || model.needsCode)
        #expect(model.password.isEmpty)
    }

    @Test
    func theLastDigitSendsTheCode() async {
        let (model, server) = await inSecondStep(.success(signedIn))
        #expect(model.needsCode)
        #expect(model.password.isEmpty)

        model.code = "12 34"
        #expect(model.code == "1234")
        #expect(!model.isBusy)
        model.code = "12345678"
        #expect(model.isBusy)
        await model.work?.value

        #expect(server.calls.last == .verify(Secret("token"), Secret("123456"), false))
        #expect(server.calls.count == 2)
    }

    @Test
    func aWrongCodeIsClearedAndAnotherOneCanBeSent() async {
        let (model, server) = await inSecondStep(.failure(.wrongCode), .success(signedIn))
        model.code = "111111"
        // What is typed during the request would be lost.
        model.code = "11111"
        #expect(model.code == "111111")
        await model.work?.value

        #expect(model.failure == .wrongCode)
        #expect(model.code.isEmpty)
        #expect(model.needsCode)

        model.code = "2"
        #expect(model.failure == nil)
        model.code = "222222"
        await model.work?.value
        #expect(server.calls.last == .verify(Secret("token"), Secret("222222"), false))
    }

    @Test
    func aBackupCodeIsSentOnRequestOnly() async {
        let (model, server) = await inSecondStep(.success(signedIn))
        model.code = "12"
        model.isBackup = true
        #expect(model.code.isEmpty)
        #expect(!model.canVerify)

        model.code = "abcd-efgh"
        #expect(!model.isBusy)
        model.verify()
        await model.work?.value

        #expect(server.calls.last == .verify(Secret("token"), Secret("abcd-efgh"), true))
    }

    @Test
    func theSecondStepCanBeCanceled() async {
        let (model, _) = await inSecondStep(.failure(.wrongCode))
        model.isBackup = true

        model.cancelSecondStep()

        #expect(!model.needsCode)
        #expect(!model.isBackup)
        #expect(model.email == "person@example.org")
        model.verify()
        #expect(!model.isBusy)
    }

    @Test
    func digitsOfOtherScriptsAreNoCode() async {
        let (model, _) = await inSecondStep(.success(signedIn))
        model.code = "١٢٣456"
        #expect(model.code == "456")
    }
}
