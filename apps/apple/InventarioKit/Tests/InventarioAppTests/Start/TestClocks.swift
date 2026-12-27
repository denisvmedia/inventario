import Synchronization

/// A clock on which every wait is over at once.
struct HastyClock: Clock {
    var now: ContinuousClock.Instant { .now }
    var minimumResolution: Duration { .zero }

    func sleep(until deadline: ContinuousClock.Instant, tolerance: Duration?) async throws {}
}

/// A clock on which a wait ends only when it is canceled.
nonisolated final class PatientClock: Clock {
    let minimumResolution = Duration.zero
    private let state = Mutex((begun: 0, underWay: 0))

    var now: ContinuousClock.Instant { .now }
    /// The number of all waits so far.
    var begun: Int { state.withLock { $0.begun } }
    var underWay: Int { state.withLock { $0.underWay } }

    func sleep(until deadline: ContinuousClock.Instant, tolerance: Duration?) async throws {
        state.withLock { $0 = ($0.begun + 1, $0.underWay + 1) }
        defer { state.withLock { $0.underWay -= 1 } }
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

/// A clock on which short waits end at once and longer ones only when they are canceled. `onSleep` hears about each.
struct NappingClock: Clock {
    let wakesAfter: Duration
    let onSleep: @Sendable (Duration) -> Void
    /// Time stands still, so a wait has exactly the length that the caller wants.
    let now = ContinuousClock.now
    var minimumResolution: Duration { .zero }

    func sleep(until deadline: ContinuousClock.Instant, tolerance: Duration?) async throws {
        let duration = now.duration(to: deadline)
        onSleep(duration)
        if duration > wakesAfter { try await Task.sleep(for: .seconds(3600)) }
    }
}
