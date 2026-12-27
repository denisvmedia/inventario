import InventarioCore
import Observation

/// What the server says about the operator who is signed in.
@Observable
final class OperatorModel {
    enum Stage: Equatable {
        case loading
        case failed(Failure)
        case loaded(OperatorProfile)
    }

    private(set) var stage = Stage.loading
    /// The role that the server has named last, at the sign-in or in the profile. Nil when the app does not know it.
    /// Whatever needs a role stays away then.
    private(set) var role: OperatorRole?
    private let request: () async throws -> OperatorProfile

    /// `account` is the one from the sign-in, and `request` asks the server for the profile.
    init(_ account: Account, _ request: @escaping () async throws -> OperatorProfile) {
        role = OperatorRole(rawValue: account.role)
        self.request = request
    }

    /// Asks the server, unless it has given the profile and the app knows the role in it.
    func load() async {
        if case .loaded = stage, role != nil { return }
        stage = .loading
        do {
            let profile = try await request()
            role = profile.role
            stage = .loaded(profile)
        } catch let failure as Failure {
            stage = .failed(failure)
        } catch {
            // The view has gone, or the session is over. The next view asks again.
        }
    }
}
