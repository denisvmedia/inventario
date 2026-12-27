import InventarioCore
import Testing

@testable import InventarioApp

@Suite(.timeLimit(.minutes(5)))
struct TwoStepSetupModelTests {
    private let server = StubAccount()
    private let codes = BackupCodes(["aaaa", "bbbb"])

    private var model: TwoStepSetupModel { TwoStepSetupModel(server, setup: .sample) }

    private func turnOn(_ model: TwoStepSetupModel, _ code: String = "123456") async {
        model.code = code
        model.turnOn()
        await model.submission.end()
    }

    @Test
    func theRightCodeBringsTheBackupCodes() async {
        let model = model

        await turnOn(model, "123 456")

        #expect(model.codes == codes)
        #expect(!model.isOnWithoutCodes)
        #expect(model.code.isEmpty)
        #expect(server.requests == ["turn on 123456"])
    }

    @Test
    func aWrongCodeStaysInTheSetup() async {
        let model = model
        server.change { $0.refusals = ["turn on 111111": .wrongCode] }

        await turnOn(model, "111111")

        #expect(model.submission.failure == .wrongCode)
        #expect(model.codes == nil)
        #expect(!model.isOnWithoutCodes)
        #expect(model.code == "111111")
        model.code = "11111"
        #expect(model.submission.failure == nil)
    }

    /// The server has taken the code, and it refuses every other one from then on.
    @Test(arguments: [Failure.network, .wrongCode])
    func aSetupWhoseAnswerIsLostIsOver(failure: Failure) async {
        let model = model
        server.change {
            $0.refusals = ["turn on 123456": failure]
            $0.status = .active(backupCodes: 10)
        }

        await turnOn(model)

        #expect(model.isOnWithoutCodes)
        #expect(model.codes == nil)
        #expect(model.submission.failure == nil)
        #expect(server.requests == ["turn on 123456", "status"])
    }

    @Test
    func theSetupStaysWhileTheServerIsOutOfReach() async {
        let model = model
        server.change { $0.failure = .network }

        await turnOn(model)

        #expect(model.submission.failure == .network)
        #expect(!model.isOnWithoutCodes)
    }

    @Test(arguments: [("", ""), ("12345", "12345"), ("12a3-4567", "123456"), ("１２３", "")])
    func theFieldTakesSixDigitsAndDoesNotSendThem(entered: String, shown: String) {
        let model = model

        model.code = entered

        #expect(model.code == shown)
        #expect(model.canTurnOn == (shown.count == 6))
        if !model.canTurnOn { model.turnOn() }
        #expect(server.requests.isEmpty)
    }
}
