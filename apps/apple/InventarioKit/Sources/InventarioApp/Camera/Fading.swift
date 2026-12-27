import Foundation
import Observation

/// A value that goes away by itself some time after it was last shown.
@Observable
final class Fading<Value: Equatable> {
    private(set) var value: Value?
    @ObservationIgnored private var end = ContinuousClock.now
    @ObservationIgnored private var timer: Task<Void, Never>?
    @ObservationIgnored private let time: Duration

    init(_ time: Duration) { self.time = time }

    /// Shows a value for the whole time, also when it is there already. Returns whether it is a new one.
    @discardableResult
    func show(_ new: Value) -> Bool {
        end = .now + time
        guard new != value else { return false }
        value = new
        timer?.cancel()
        // The time can become longer until then, many times in a second.
        timer = Task {
            while end > .now {
                guard (try? await Task.sleep(until: end)) != nil else { return }
            }
            value = nil
        }
        return true
    }

    func hide() {
        timer?.cancel()
        if value != nil { value = nil }
    }
}
