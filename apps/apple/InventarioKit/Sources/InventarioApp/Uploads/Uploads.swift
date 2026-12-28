import Foundation
import InventarioCore
import Observation

/// The files that are on their way to the server, as the screens see them. The queue behind it does the work.
@Observable
final class Uploads {
    private static var ofThisApp: Uploads?

    private(set) var state: UploadQueue.State
    @ObservationIgnored private let queue: UploadQueue?
    @ObservationIgnored private var connections: Connections?
    @ObservationIgnored private var owner: DataOwner?
    /// The places whose files are in sight, for each `UploadsRow` on the screen.
    @ObservationIgnored private var rows: [UUID: Set<UploadTarget>] = [:]

    /// The ones of this app. There is one queue in the process, because two would send the same files.
    static func ofThisApp(_ connections: Connections) -> Uploads {
        if let ofThisApp { return ofThisApp }
        let uploads = Uploads(UploadQueue(connections, folders: .ofThisApp))
        uploads.connections = connections
        ofThisApp = uploads
        return uploads
    }

    /// Without a queue it stays as it is. That is for previews and for tests of the views.
    init(_ queue: UploadQueue? = nil, state: UploadQueue.State = .init()) {
        self.queue = queue
        self.state = state
    }

    // MARK: What the screens show

    /// How many files are not on the server yet, also those that failed.
    var unsent: Int { state.uploads.count }

    /// The same before `run`, from what the device has.
    func countUnsent() async -> Int {
        guard let queue else { return unsent }
        for await state in await queue.updates() { return state.uploads.count }
        return unsent
    }

    /// How many files wait until somebody signs in on the server of this scope again.
    func waiting(in scope: String) -> Int {
        state.uploads.count { $0.target.owner.scope == scope }
    }

    /// The files that somebody has added in an inventory. A backup is one of them.
    func files(in workspace: Workspace) -> [Upload] {
        state.uploads.filter { workspace.isPlace(of: $0.target) }
    }

    func files(for target: UploadTarget) -> [Upload] {
        state.uploads.filter { $0.target == target }
    }

    /// How many photos and documents of an inventory did not arrive. The list of the files has no backups.
    func failed(in workspace: Workspace) -> Int {
        files(in: workspace).count { $0.needsAttention && !$0.target.isBackup }
    }

    /// Goes up when the last file of a place in this inventory has arrived.
    func arrivals(in workspace: Workspace) -> Int {
        state.arrivals.reduce(0) { workspace.isPlace(of: $1.key) ? $0 + $1.value : $0 }
    }

    /// Notes which files a row on the screen tells about. Nil when it has gone.
    func row(_ id: UUID, shows targets: Set<UploadTarget>?) {
        rows[id] = targets
    }

    func isInSight(_ target: UploadTarget) -> Bool {
        rows.values.contains { $0.contains(target) }
    }

    // MARK: What a person does

    /// Copies files to the device and sends them. `onFailure` gets why some of them could not be copied.
    func take(_ files: [PickedFile], to target: UploadTarget, onFailure: @escaping (Failure) -> Void) {
        guard let queue, !files.isEmpty else { return }
        // The access to the originals ends with the app, so it must not stop in the middle of a copy.
        let time = BackgroundTime()
        Task {
            let failures = await queue.take(files, to: target, names: .shown)
            if let failure = failures.first { onFailure(failure) }
            time.end()
        }
    }

    func retry(_ files: [Upload]) {
        Task { await queue?.retry(Set(files.map(\.id))) }
    }

    func discard(_ files: [Upload]) {
        Task { await queue?.discard(Set(files.map(\.id))) }
    }

    // MARK: What the app does

    /// Keeps `state` up to date and sends what waits, as long as its task runs.
    func run() async {
        guard let queue else { return }
        let states = await queue.updates()
        async let work: Void = queue.run()
        async let session: Void = watchAccount(queue)
        for await state in states {
            self.state = state
            if connections != nil { ContinuedUploads.shared.update(state, owner: owner, queue: queue) }
        }
        await session
        await work
    }

    /// A signed-out account can still have local records but no longer owns system progress.
    private func watchAccount(_ queue: UploadQueue) async {
        guard let connections else { return }
        for await change in await connections.updates() {
            if case .active(let active) = change { owner = active.owner } else { owner = nil }
            ContinuedUploads.shared.update(state, owner: owner, queue: queue)
        }
    }

    /// The server may be in reach again.
    func resume() async {
        await queue?.resume()
    }

    /// Returns when nothing is on its way.
    func settled() async {
        await queue?.settled()
    }

    /// Drops the files of everybody else and returns how many there were.
    func keepOnly(_ kept: Set<Kept>) async -> Int {
        await queue?.keepOnly(kept) ?? 0
    }

    /// How many files the device loses when this account signs in.
    func lost(to next: DataOwner) async -> Int {
        await queue?.lost(to: next) ?? 0
    }
}

extension Workspace {
    /// Where a file goes that belongs to an item or a place of this inventory. Nil is for one that belongs to nothing.
    func target(_ entity: String?, _ kind: UploadTarget.Kind = .commodity) -> UploadTarget {
        UploadTarget(owner: owner, inventory: inventory.slug, entity: entity, kind: kind)
    }

    fileprivate func isPlace(of target: UploadTarget) -> Bool {
        target.owner == owner && target.inventory == inventory.slug
    }
}

extension FileName.Defaults {
    /// The names in the language of the app.
    static var shown: FileName.Defaults {
        FileName.Defaults(
            photo: String(localized: .Item.photoFileName), document: String(localized: .Item.documentFileName)
        )
    }
}

extension Upload {
    /// What a person reads about a file that did not arrive. Nil while nothing has gone wrong. `offline` says that the
    /// server is out of reach.
    func note(offline: LocalizedStringResource = .Uploads.uploadWaits) -> LocalizedStringResource? {
        if paused { return .Uploads.uploadPaused }
        guard let failure else { return nil }
        if failure == .network { return offline }
        return triesAgain || failure == .rateLimited ? .Uploads.uploadAgain : failure.uploadText
    }
}

extension Failure {
    /// What went wrong with a file. It has no values that a person could check.
    var uploadText: LocalizedStringResource { self == .invalidFields ? .Uploads.uploadRefused : text }
}
