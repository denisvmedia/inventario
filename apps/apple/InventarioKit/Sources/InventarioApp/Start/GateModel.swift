import InventarioCore
import Observation

/// Opens the connection of the app and follows it.
@Observable
final class GateModel {
    enum Stage: Equatable {
        /// Nobody has asked the store yet, so there is nothing to show.
        case starting
        /// The store cannot be read. A server and a session may be in it.
        case unreadable
        case noServer
        case ready(Connections.Active)
    }

    private(set) var stage = Stage.starting
    private let connections: Connections

    init(_ connections: Connections) {
        self.connections = connections
    }

    /// Runs as long as the view is there. Another window can restore the connection, too.
    func follow() async {
        await restore()
        #if DEBUG
        await connections.signInForTest()
        #endif
        for await state in await connections.updates() {
            switch state {
            case .unknown: break
            case .noServer: stage = .noServer
            case .active(let active): stage = .ready(active)
            }
        }
    }

    /// Whether the store could be read.
    @discardableResult
    func restore() async -> Bool { await open { try await connections.restore() } }

    /// Forgets what the store has. The person has agreed. Returns whether the store took it.
    func startOver() async -> Bool { await open { try await connections.reset() } }

    private func open(_ step: () async throws -> Void) async -> Bool {
        do {
            try await step()
            return true
        } catch {
            stage = .unreadable
            return false
        }
    }
}
