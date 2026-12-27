import InventarioCore
import Testing

@testable import InventarioApp

@Suite(.timeLimit(.minutes(5)))
struct SignInModelTests {
    private func inSecondStep(_ answers: Result<SignInResult, Failure>...) async -> (SignInModel, TestSignInServer) {
        let server = TestSignInServer(.success(.sampleCode), answers[0], answers.count > 1 ? answers[1] : answers[0])
        let model = SignInModel(server)
        (model.email, model.password) = ("person@example.org", "Password1")
        model.signIn()
        await model.work?.value
        return (model, server)
    }

    /// The app has signed in by itself with a new password, and the server wants the code.
    @Test
    func aTokenFromElsewhereBeginsWithTheCode() async {
        let server = TestSignInServer(.success(.sample))
        let model = SignInModel(server, token: Secret("token"))
        #expect(model.needsCode)

        model.code = "123456"
        await model.work?.value

        #expect(server.calls == [.verify(Secret("token"), Secret("123456"), false)])
    }

    @Test
    func theEmailLosesItsSpacesAndThePasswordDoesNot() async {
        let server = TestSignInServer(.success(.sample))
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
        let model = SignInModel(TestSignInServer(.failure(.credentials)))
        (model.email, model.password) = ("person@example.org", "wrong")

        model.signIn()
        await model.work?.value

        #expect(model.failure == .credentials)
        #expect(model.password.isEmpty)
        #expect(model.email == "person@example.org")
    }

    @Test
    func aRefusalIsAboutTheEmailThatWasSent() async {
        let model = SignInModel(TestSignInServer(.failure(.operatorTwoStep)))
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
        let server = TestSignInServer(answer)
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
        let (model, server) = await inSecondStep(.success(.sample))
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
        let (model, server) = await inSecondStep(.failure(.wrongCode), .success(.sample))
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
        let (model, server) = await inSecondStep(.success(.sample))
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
        let (model, _) = await inSecondStep(.success(.sample))
        model.code = "١٢٣456"
        #expect(model.code == "456")
    }

    /// The person has kept the files of another account. That is no error, and the code cannot be used again.
    @Test
    func aDeclinedSignInGoesBackToTheEmail() async {
        let (model, server) = await inSecondStep(.success(.declined))
        #expect(model.needsCode)

        model.code = "123456"
        await model.work?.value

        #expect(server.calls.count == 2)
        #expect(!model.needsCode)
        #expect(model.failure == nil)
        #expect(!model.isBusy)
        #expect(model.email == "person@example.org")
        #expect(model.password.isEmpty)
    }
}
