import InventarioCore
import Observation

/// Checks an address and makes it the server of the app.
@Observable
final class ServerModel {
    enum Phase: Equatable {
        case editing
        case checking
        /// Another server is there. The person has to agree, because the session on the present one ends.
        case confirming(Endpoint)
        /// The session on the previous server is ending. There is no way back from here.
        case switching
        case done
    }

    /// How long a question of the system may take to appear after the request that it is about has failed.
    static let questionDelay = Duration.seconds(1)
    /// How often a refused check is repeated.
    static let permissionInterval = Duration.seconds(2)

    /// The server that is in use. Nil at the first start.
    let current: Endpoint?
    let presence: Presence
    var address: String {
        didSet {
            guard address != oldValue else { return }
            failure = nil
            // The answer would be about an address that is no longer in the field.
            if phase == .checking { cancel() }
        }
    }
    private(set) var phase = Phase.editing
    private(set) var failure: Failure?

    private let check: (Endpoint) async throws -> Void
    private let select: (Endpoint) async throws -> Void
    private(set) var work: Task<Void, Never>?

    init(
        current: Endpoint?, presence: Presence = Presence(), check: @escaping (Endpoint) async throws -> Void,
        select: @escaping (Endpoint) async throws -> Void
    ) {
        self.current = current
        self.presence = presence
        self.check = check
        self.select = select
        address = current?.label ?? ""
    }

    convenience init(current: Endpoint?, connections: Connections) {
        self.init(current: current, check: connections.check, select: connections.select)
    }

    var isBusy: Bool { phase == .checking || phase == .switching }
    var canConnect: Bool { phase == .editing && !address.isBlank }

    func connect() {
        guard canConnect else { return }
        failure = nil
        let endpoint: Endpoint
        do {
            endpoint = try Endpoint(address)
        } catch {
            failure = error
            return
        }
        phase = .checking
        run { model in
            try await model.reach(endpoint)
            // An edit can come between the answer and this step.
            try Task.checkCancellation()
            if let current = model.current, current != endpoint {
                model.phase = .confirming(endpoint)
            } else {
                try await model.use(endpoint)
            }
        }
    }

    /// The person agrees to leave the present server.
    func confirm() {
        guard case .confirming(let endpoint) = phase else { return }
        phase = .switching
        run { try await $0.use(endpoint) }
    }

    /// Ends a check, or says no to the change. The present server stays.
    func cancel() {
        guard phase != .switching, phase != .done else { return }
        work?.cancel()
        phase = .editing
    }

    /// Goes on as soon as the person allows the local network, in the question of the system or in the settings. The
    /// system does not tell the app about the answer, so the refused check is repeated. It ends inside the device.
    func waitForPermission() async {
        while failure == .localNetworkDenied, let endpoint = try? Endpoint(address) {
            do {
                try await presence.wait(Self.permissionInterval)
                try await check(endpoint)
            } catch Failure.localNetworkDenied {
                continue
            } catch {
                // The check that the person sees finds the same and says it.
            }
            guard !Task.isCancelled, failure == .localNetworkDenied else { return }
            connect()
        }
    }

    private func use(_ endpoint: Endpoint) async throws {
        phase = .switching
        try await select(endpoint)
        phase = .done
    }

    /// The first request to an address in the local network makes the system ask for permission, and it can fail before
    /// the person has answered. So the check is repeated after a question.
    private func reach(_ endpoint: Endpoint) async throws {
        let interruptions = presence.interruptions
        do {
            try await check(endpoint)
        } catch let failure as Failure where [.localNetworkDenied, .network].contains(failure) {
            guard try await presence.wasInterrupted(since: interruptions, orWithin: Self.questionDelay) else {
                throw failure
            }
            try await check(endpoint)
        }
    }

    private func run(_ step: @escaping (ServerModel) async throws -> Void) {
        work = Task {
            do {
                try await step(self)
            } catch {
                guard !Task.isCancelled else { return }
                failure = error as? Failure ?? .unexpected
                phase = .editing
            }
        }
    }
}
