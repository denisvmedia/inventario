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

/// The setup of the second step: the first code of the authenticator app, and then the backup codes.
///
/// It has secrets, so it is only in memory and goes away with its sheet.
@Observable
final class TwoStepSetupModel {
    let setup: TwoStepSetup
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
    /// The server gives them only once.
    private(set) var codes: BackupCodes?
    /// Whether the second step is on, but its backup codes got lost on their way.
    private(set) var isOnWithoutCodes = false
    private var entry = ""
    @ObservationIgnored private let service: any TwoStepService

    init(_ service: any TwoStepService, setup: TwoStepSetup) {
        self.service = service
        self.setup = setup
    }

    var canTurnOn: Bool { code.count == SignInModel.codeLength }

    func turnOn() {
        guard canTurnOn else { return }
        submission.run { [service, code] () -> BackupCodes? in
            do {
                return try await service.turnOnTwoStep(code: Secret(code))
            } catch {
                // The answer to this code or to one before can have been lost. The server refuses every code then, and
                // it does not say why.
                guard case .active? = try? await service.twoStepStatus() else { throw error }
                return nil
            }
        } onSuccess: { [self] codes in
            code = ""
            self.codes = codes
            isOnWithoutCodes = codes == nil
        }
    }
}
