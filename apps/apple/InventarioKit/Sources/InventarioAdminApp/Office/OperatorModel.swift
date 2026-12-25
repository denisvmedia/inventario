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
    private let request: () async throws -> OperatorProfile

    init(_ request: @escaping () async throws -> OperatorProfile) {
        self.request = request
    }

    convenience init(_ connection: Connection) {
        self.init(connection.operatorProfile)
    }

    /// Nil until the server has named a role that the app knows. Whatever needs a role stays away until then.
    var role: OperatorRole? {
        if case .loaded(let profile) = stage { profile.role } else { nil }
    }

    /// Asks the server, unless the role is known.
    func load() async {
        guard role == nil else { return }
        stage = .loading
        do {
            stage = .loaded(try await request())
        } catch let failure as Failure {
            stage = .failed(failure)
        } catch {
            // The view has gone, or the session is over. The next view asks again.
        }
    }
}
