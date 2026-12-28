import BackgroundTasks
import Foundation
import InventarioCore

/// One progress display for the open account. No file names, item titles or server details on the lock screen.
public final class ContinuedUploads {
    static let shared = ContinuedUploads()
    private static let identifier = (Bundle.main.bundleIdentifier ?? "") + ".uploads.queue"

    private var registered = false
    private var task: BGContinuedProcessingTask?
    private var queue: UploadQueue?
    private var batch = UploadBatch()
    private var generation = UUID()

    /// The inventory app registers once, at launch. The operator app never registers this identifier.
    public static func register() {
        guard !shared.registered else { return }
        shared.registered = BGTaskScheduler.shared.register(
            forTaskWithIdentifier: identifier, using: .main
        ) { task in
            MainActor.assumeIsolated {
                guard let processing = task as? BGContinuedProcessingTask else {
                    task.setTaskCompleted(success: false)
                    return
                }
                shared.start(processing)
            }
        }
    }

    func update(_ state: UploadQueue.State, owner: DataOwner?, queue: UploadQueue) {
        guard registered else { return }
        if batch.owner != owner { finish(success: false) }
        guard let owner else { return }
        let wasEmpty = batch.pending.isEmpty
        batch.update(state, owner: owner)
        if batch.pending.isEmpty {
            finish(success: !batch.failed)
        } else if wasEmpty {
            self.queue = queue
            submit()
        } else {
            showProgress()
        }
    }

    private func submit() {
        let request = BGContinuedProcessingTaskRequest(
            identifier: Self.identifier, title: "Inventario", subtitle: subtitle
        )
        // Never start a stale batch later. A refusal leaves the foreground worker and its short grace period alone.
        request.strategy = .fail
        do {
            try BGTaskScheduler.shared.submit(request)
        } catch {
            queue = nil
        }
    }

    private var subtitle: String { String(localized: .Uploads.uploadingFiles(batch.pending.count)) }

    private func start(_ processing: BGContinuedProcessingTask) {
        guard queue != nil, task == nil, !batch.pending.isEmpty else {
            processing.setTaskCompleted(success: false)
            return
        }
        task = processing
        let token = generation
        processing.expirationHandler = { @Sendable in
            Task { @MainActor in await ContinuedUploads.shared.stop(token) }
        }
        showProgress()
    }

    private func showProgress() {
        guard let task else { return }
        task.progress.totalUnitCount = Int64(batch.total)
        task.progress.completedUnitCount = Int64(batch.total - batch.pending.count)
        task.updateTitle(task.title, subtitle: subtitle)
    }

    private func stop(_ token: UUID) async {
        guard token == generation, let queue else { return }
        let ids = batch.pending
        batch.failed = true
        await queue.pause(ids)
        if generation == token { finish(success: false) }
    }

    private func finish(success: Bool) {
        if let task {
            task.expirationHandler = nil
            if success { task.progress.completedUnitCount = task.progress.totalUnitCount }
            task.setTaskCompleted(success: success)
        } else if queue != nil {
            BGTaskScheduler.shared.cancel(taskRequestWithIdentifier: Self.identifier)
        }
        generation = UUID()
        task = nil
        queue = nil
        batch = UploadBatch()
    }
}

/// A retry joins the same batch only if the previous one is still running.
struct UploadBatch {
    private(set) var owner: DataOwner?
    private(set) var pending: Set<UUID> = []
    private(set) var total = 0
    var failed = false

    mutating func update(_ state: UploadQueue.State, owner: DataOwner) {
        self.owner = owner
        var next = Set<UUID>()
        for file in state.uploads where file.target.owner == owner {
            if state.continuing.contains(file.id) {
                next.insert(file.id)
            } else if pending.contains(file.id) && file.needsAttention {
                failed = true
            }
        }
        total += next.subtracting(pending).count
        pending = next
    }
}
