/// Counts the calls of an actor, and tells others when the last one has ended.
struct CallsUnderWay {
    private var count = 0
    private var waiting: [CheckedContinuation<Void, Never>] = []

    var isEmpty: Bool { count == 0 }

    mutating func begin() { count += 1 }

    mutating func end() {
        count -= 1
        guard isEmpty else { return }
        waiting.forEach { $0.resume() }
        waiting = []
    }

    /// Resumes `continuation` when no call is under way, which can be at once.
    mutating func onEnd(_ continuation: CheckedContinuation<Void, Never>) {
        if isEmpty { continuation.resume() } else { waiting.append(continuation) }
    }
}
