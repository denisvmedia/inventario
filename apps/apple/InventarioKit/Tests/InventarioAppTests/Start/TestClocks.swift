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
