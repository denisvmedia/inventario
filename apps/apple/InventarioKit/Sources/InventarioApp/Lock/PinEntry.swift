import InventarioCore
import Observation

/// The digits of a PIN while a person types them.
@Observable
final class PinEntry {
    /// How long the dots stay red after a refusal.
    private static let refusalTime = Duration.milliseconds(400)

    /// How many digits the PIN has. It is checked at the last one. Nil for a new PIN, which the person confirms.
    let length: Int?
    private(set) var digits = ""
    /// Goes up with each key that has done something.
    private(set) var presses = 0
    /// Goes up with each PIN that was refused.
    private(set) var refusals = 0
    /// Whether the dots still show the PIN that was refused.
    private(set) var isRefused = false
    /// Whether the PIN was accepted.
    @ObservationIgnored private let enter: (String) -> Bool

    init(length: Int?, enter: @escaping (String) -> Bool) {
        self.length = length
        self.enter = enter
    }

    var places: Int { length ?? LockRules.length.upperBound }
    var filled: Int { isRefused ? places : digits.count }
    var canSubmit: Bool { length == nil && digits.count >= LockRules.length.lowerBound }

    func type(_ digit: Character) {
        guard digits.count < places else { return }
        isRefused = false
        presses += 1
        digits.append(digit)
        if digits.count == length { submit() }
    }

    func erase() {
        guard !digits.isEmpty else { return }
        presses += 1
        digits.removeLast()
    }

    func clear() {
        digits = ""
        isRefused = false
    }

    func submit() {
        guard length != nil || canSubmit else { return }
        let pin = digits
        digits = ""
        guard !enter(pin) else { return }
        refusals += 1
        isRefused = length != nil
        let number = refusals
        Task {
            try? await Task.sleep(for: Self.refusalTime)
            if number == refusals { isRefused = false }
        }
    }
}
