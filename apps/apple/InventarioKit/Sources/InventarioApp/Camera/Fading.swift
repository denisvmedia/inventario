import Foundation
import Observation

/// A value that goes away by itself some time after it was last shown.
@Observable
final class Fading<Value: Equatable> {
    private(set) var value: Value?
    @ObservationIgnored private var end = ContinuousClock.now
    @ObservationIgnored private var timer: Task<Void, Never>?
    @ObservationIgnored private let time: Duration

    @ObservationIgnored private let now: () -> ContinuousClock.Instant
    @ObservationIgnored private let sleep: (ContinuousClock.Instant) async throws -> Void

    init<C: Clock>(_ time: Duration, clock: C = ContinuousClock()) where C.Instant == ContinuousClock.Instant {
        self.time = time
        now = { clock.now }
        sleep = { try await clock.sleep(until: $0, tolerance: nil) }
    }

    deinit { timer?.cancel() }

    /// Shows a value for the whole time, also when it is there already. Returns whether it is a new one.
    @discardableResult
    func show(_ new: Value) -> Bool {
        end = now() + time
        guard new != value else { return false }
        value = new
        timer?.cancel()
        // The time can become longer until then, many times in a second.
        timer = Task { [weak self, now, sleep] in
            while let end = self?.end, end > now() {
                guard (try? await sleep(end)) != nil else { return }
            }
            if !Task.isCancelled { self?.value = nil }
        }
        return true
    }

    func hide() {
        timer?.cancel()
        if value != nil { value = nil }
    }
}
