import InventarioCore
import Observation

/// What the page of the second step asks the server for.
protocol TwoStepService: Sendable {
    func twoStepStatus() async throws -> TwoStepStatus
    func setUpTwoStep() async throws -> TwoStepSetup
    func turnOnTwoStep(code: Secret) async throws -> BackupCodes
    func newBackupCodes(code: Secret) async throws -> BackupCodes
    func turnOffTwoStep(password: Secret, code: Secret) async throws
}

extension Connection: TwoStepService {}

/// The second step of the sign-in: whether it is on, its setup, and the backup codes that are shown once.
///
/// It has secrets, so it is only in memory and goes away with its page.
@Observable
final class TwoStepModel {
    enum Stage: Equatable, Confidential {
        case loading
        case failed(Failure)
        case status(TwoStepStatus)
        case setup(TwoStepSetup)
        case codes(BackupCodes)
    }

    private(set) var stage = Stage.loading
    /// The request of the page. The sheets have their own.
    let submission = Submission()
    /// The first code of the authenticator app.
    var code: String {
        get { entry }
        set {
            let old = entry
            entry = SignInModel.digits(of: newValue)
            if entry != old { submission.reset() }
        }
    }
    private var entry = ""
    @ObservationIgnored private let service: any TwoStepService

    init(_ service: any TwoStepService) {
        self.service = service
    }

    var canTurnOn: Bool { code.count == SignInModel.codeLength }

    /// Whether the person would lose something that the server does not show again.
    var hasCodes: Bool { if case .codes = stage { true } else { false } }

    /// Asks for the status, unless the person is in the middle of something.
    func load() async {
        switch stage {
        case .setup, .codes: return
        case .loading, .failed, .status: await loadStatus()
        }
    }

    private func loadStatus() async {
        do {
            let status = try await service.twoStepStatus()
            stage = .status(status)
        } catch {
            guard let failure = error as? Failure else { return }
            // A status that was there stays.
            if case .status = stage { return }
            stage = .failed(failure)
        }
    }

    func setUp() {
        submission.run { [service] in try await service.setUpTwoStep() } onSuccess: { [self] setup in
            code = ""
            stage = .setup(setup)
        }
    }

    func turnOn() {
        guard canTurnOn else { return }
        submission.run { [service, code] in
            try await service.turnOnTwoStep(code: Secret(code))
        } onSuccess: { [self] codes in
            code = ""
            stage = .codes(codes)
        }
    }

    func newBackupCodes(code: Secret) async throws {
        stage = .codes(try await service.newBackupCodes(code: code))
    }

    /// The person has the codes. They leave the memory of the app.
    func finish() async {
        stage = .loading
        await loadStatus()
    }

    func turnOff(password: Secret, code: Secret) async throws {
        try await service.turnOffTwoStep(password: password, code: code)
        stage = .status(.off)
    }
}
