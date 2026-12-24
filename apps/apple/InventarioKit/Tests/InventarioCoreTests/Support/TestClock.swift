import Foundation

/// A clock that stands still until a test moves it.
final class TestClock: Clock, Sendable {
    struct Instant: InstantProtocol {
        let offset: Duration

        func advanced(by duration: Duration) -> Instant { Instant(offset: offset + duration) }
        func duration(to other: Instant) -> Duration { other.offset - offset }
        static func < (left: Instant, right: Instant) -> Bool { left.offset < right.offset }
    }

    private struct State {
        var now = Instant(offset: .zero)
        var deadlines: [UUID: Instant] = [:]

        var rests: [Duration] { deadlines.values.map(now.duration).filter { $0 > .zero } }
    }

    private let state = Watched(State())

    var now: Instant { state.value.now }
    var minimumResolution: Duration { .zero }
    /// How long each sleeper still sleeps.
    var rests: [Duration] { state.value.rests }

    func sleep(until deadline: Instant, tolerance: Duration? = nil) async throws {
        try Task.checkCancellation()
        let id = UUID()
        state.change { $0.deadlines[id] = deadline }
        defer { state.change { $0.deadlines[id] = nil } }
        try await withTaskCancellationHandler {
            _ = try await state.first { $0.now >= deadline }
        } onCancel: {
            state.change { $0.deadlines[id] = nil }
        }
    }

    func advance(by duration: Duration) {
        state.change { $0.now = $0.now.advanced(by: duration) }
    }

    /// Waits until somebody sleeps for exactly this long.
    func hasSleeper(for rest: Duration) async throws {
        try await state.first { $0.rests.contains(rest) }
    }

    func hasNoSleeper(for rest: Duration) async throws {
        try await state.first { !$0.rests.contains(rest) }
    }
}
