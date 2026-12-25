import Foundation

/// Does work one time for all who ask for it while it is under way. A caller that is canceled stops waiting at once.
/// The work goes on for the others, and it is canceled when nobody is left.
actor SharedWork<Key: Hashable & Sendable, Value: Sendable> {
    private struct Job {
        let id: UUID
        let task: Task<Void, Never>
        var callers: [UUID: CheckedContinuation<Value, any Error>] = [:]
    }

    private var jobs: [Key: Job] = [:]

    /// How many wait for this work.
    func callers(for key: Key) -> Int { jobs[key]?.callers.count ?? 0 }

    func value(for key: Key, _ work: @escaping @Sendable () async throws -> Value) async throws -> Value {
        try Task.checkCancellation()
        let caller = UUID()
        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                if jobs[key] == nil { jobs[key] = start(work, for: key) }
                jobs[key]?.callers[caller] = continuation
            }
        } onCancel: {
            // This runs on the actor, so after the caller has joined.
            Task { await self.leave(key, caller) }
        }
    }

    private func start(_ work: @escaping @Sendable () async throws -> Value, for key: Key) -> Job {
        let id = UUID()
        let task = Task {
            let result: Result<Value, any Error>
            do {
                result = .success(try await work())
            } catch {
                result = .failure(error)
            }
            finish(id, for: key, with: result)
        }
        return Job(id: id, task: task)
    }

    /// Another job can have the key by now, when everybody has left this one.
    private func finish(_ id: UUID, for key: Key, with result: Result<Value, any Error>) {
        guard jobs[key]?.id == id, let job = jobs.removeValue(forKey: key) else { return }
        for caller in job.callers.values { caller.resume(with: result) }
    }

    private func leave(_ key: Key, _ caller: UUID) {
        guard let continuation = jobs[key]?.callers.removeValue(forKey: caller) else { return }
        continuation.resume(throwing: CancellationError())
        // Whoever asks from now on gets a new job, and not one that is about to end.
        if jobs[key]?.callers.isEmpty == true { jobs.removeValue(forKey: key)?.task.cancel() }
    }
}
