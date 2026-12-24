import Foundation

/// Lets a limited number of tasks through at once. The others wait in their order.
actor Gate {
    private var free: Int
    private var waiting: [(id: UUID, continuation: CheckedContinuation<Bool, Never>)] = []

    /// How many wait for their turn.
    var line: Int { waiting.count }

    init(limit: Int) {
        free = limit
    }

    /// False when nobody can go through now. Otherwise `leave` has to follow.
    func enterNow() -> Bool {
        guard free > 0 else { return false }
        free -= 1
        return true
    }

    /// False when the task was canceled before its turn. Otherwise `leave` has to follow.
    func enter() async -> Bool {
        guard !Task.isCancelled else { return false }
        if enterNow() { return true }
        let id = UUID()
        return await withTaskCancellationHandler {
            await withCheckedContinuation { waiting.append((id, $0)) }
        } onCancel: {
            // This runs on the actor, so after the task has joined the line.
            Task { await self.giveUp(id) }
        }
    }

    func leave() {
        if waiting.isEmpty {
            free += 1
        } else {
            waiting.removeFirst().continuation.resume(returning: true)
        }
    }

    private func giveUp(_ id: UUID) {
        guard let index = waiting.firstIndex(where: { $0.id == id }) else { return }
        waiting.remove(at: index).continuation.resume(returning: false)
    }
}
