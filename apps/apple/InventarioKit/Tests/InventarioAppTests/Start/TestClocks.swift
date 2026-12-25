import Synchronization

/// A clock on which every wait is over at once.
struct HastyClock: Clock {
    var now: ContinuousClock.Instant { .now }
    var minimumResolution: Duration { .zero }

    func sleep(until deadline: ContinuousClock.Instant, tolerance: Duration?) async throws {}
}

/// A clock on which a wait ends only when it is canceled.
struct PatientClock: Clock {
    var now: ContinuousClock.Instant { .now }
    var minimumResolution: Duration { .zero }

    func sleep(until deadline: ContinuousClock.Instant, tolerance: Duration?) async throws {
        try await Task.sleep(for: .seconds(3600))
    }
}

/// A clock on which every wait is over at once, and that keeps how long each one would have been.
nonisolated final class NotingClock: Clock {
    let now = ContinuousClock.now
    let minimumResolution = Duration.zero
    private let waits = Mutex<[Duration]>([])

    var noted: [Duration] { waits.withLock { $0 } }

    func sleep(until deadline: ContinuousClock.Instant, tolerance: Duration?) async throws {
        try Task.checkCancellation()
        waits.withLock { $0.append(now.duration(to: deadline)) }
    }
}
