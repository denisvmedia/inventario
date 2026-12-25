import Observation

/// Whether the app is in front of the person. A question of the system covers it, and then it is not.
@Observable
final class Presence {
    var isActive = true {
        didSet {
            if oldValue && !isActive { interruptions += 1 }
        }
    }
    private(set) var interruptions = 0
    private let clock: any Clock<Duration>

    init(clock: any Clock<Duration> = ContinuousClock()) {
        self.clock = clock
    }

    /// Whether something has covered the app since it had this number of `interruptions`, or does so within `wait`.
    /// Returns when the app is in front again.
    func wasInterrupted(since count: Int, orWithin wait: Duration) async throws -> Bool {
        if interruptions == count {
            _ = try await withThrowingTaskGroup { group in
                group.addTask { try await self.first { self.interruptions != count } }
                group.addTask { try await self.clock.sleep(for: wait) }
                defer { group.cancelAll() }
                return try await group.next()
            }
        }
        guard interruptions != count else { return false }
        try await first { self.isActive }
        return true
    }

    func wait(_ duration: Duration) async throws {
        try await clock.sleep(for: duration)
    }

    private func first(where isMet: @escaping @MainActor @Sendable () -> Bool) async throws {
        for await isMet in Observations(isMet) where isMet { return }
        throw CancellationError()
    }
}
