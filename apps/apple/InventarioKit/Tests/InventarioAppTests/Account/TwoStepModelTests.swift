import InventarioCore
import Testing

@testable import InventarioApp

@Suite(.timeLimit(.minutes(1)))
struct TwoStepModelTests {
    private let server = StubAccount()
    private let codes = BackupCodes(["aaaa", "bbbb"])

    private func model(_ status: TwoStepStatus = .off) async -> TwoStepModel {
        server.change { $0.status = status }
        let model = TwoStepModel(server)
        await model.load()
        return model
    }

    private func modelInSetup() async -> TwoStepModel {
        let model = await model()
        model.setUp()
        await model.submission.end()
        return model
    }

    @Test
    func theSetupLeadsFromOffToOn() async {
        let model = await model()
        #expect(model.stage == .status(.off))

        model.setUp()
        await model.submission.end()
        #expect(model.stage == .setup(.sample))

        model.code = "123 456"
        model.turnOn()
        await model.submission.end()
        #expect(model.stage == .codes(codes))
        #expect(model.hasCodes)
        #expect(model.code.isEmpty)

        server.change { $0.status = .active(backupCodes: 2) }
        await model.finish()
        #expect(model.stage == .status(.active(backupCodes: 2)))
        #expect(server.requests == ["status", "set up", "turn on 123456", "status"])
    }

    /// The person reads the code in another app, and the network can be back when they return.
    @Test
    func aNewLoadTakesNothingAway() async {
        let setup = await modelInSetup()
        await setup.load()
        #expect(setup.stage == .setup(.sample))

        setup.code = "123456"
        setup.turnOn()
        await setup.submission.end()
        await setup.load()
        #expect(setup.stage == .codes(codes))
    }

    @Test
    func aWrongCodeStaysInTheSetup() async {
        let model = await modelInSetup()
        server.change { $0.failure = .wrongCode }

        model.code = "111111"
        model.turnOn()
        await model.submission.end()

        #expect(model.submission.failure == .wrongCode)
        #expect(model.stage == .setup(.sample))
        #expect(model.code == "111111")
        model.code = "11111"
        #expect(model.submission.failure == nil)
    }

    @Test(arguments: [("", ""), ("12345", "12345"), ("12a3-4567", "123456"), ("１２３", "")])
    func theFieldTakesSixDigitsAndDoesNotSendThem(entered: String, shown: String) async {
        let model = await modelInSetup()

        model.code = entered

        #expect(model.code == shown)
        #expect(model.canTurnOn == (shown.count == 6))
        if !model.canTurnOn { model.turnOn() }
        #expect(server.requests == ["status", "set up"])
    }

    @Test
    func newCodesAreShownOnce() async throws {
        let model = await model(.active(backupCodes: 1))

        try await model.newBackupCodes(code: Secret("123456"))

        #expect(model.stage == .codes(codes))
        await model.finish()
        #expect(model.stage == .status(.active(backupCodes: 1)))
    }

    @Test
    func turningOffNeedsBothSteps() async throws {
        let model = await model(.active(backupCodes: 1))
        server.change { $0.failure = .invalidFields }
        await #expect(throws: Failure.invalidFields) {
            try await model.turnOff(password: Secret("wrong"), code: Secret("123456"))
        }
        #expect(model.stage == .status(.active(backupCodes: 1)))

        server.change { $0.failure = nil }
        try await model.turnOff(password: Secret("Password1"), code: Secret("123456"))

        #expect(model.stage == .status(.off))
        #expect(server.requests.last == "turn off Password1 123456")
    }

    @Test
    func aFailureReplacesOnlyAMissingStatus() async {
        server.change { $0.failure = .network }
        let model = await model()
        #expect(model.stage == .failed(.network))

        server.change { $0.failure = nil }
        await model.load()
        #expect(model.stage == .status(.off))

        server.change { $0.failure = .network }
        await model.load()
        #expect(model.stage == .status(.off))
    }

    @Test
    func theStagesSayNothingToALog() {
        let stages: [TwoStepModel.Stage] = [.setup(.sample), .codes(codes)]
        for stage in stages {
            var text = "\(stage) \(String(reflecting: stage)) "
            dump(stage, to: &text)
            #expect(!text.contains("KEY") && !text.contains("aaaa"))
        }
    }
}
