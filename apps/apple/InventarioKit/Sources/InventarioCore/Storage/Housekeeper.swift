/// Deletes what belongs to accounts that are gone, as long as the app runs.
public struct Housekeeper: Sendable {
    private let connections: Connections
    private let folders: AccountFolders

    public init(_ connections: Connections, folders: AccountFolders) {
        self.connections = connections
        self.folders = folders
    }

    /// Runs until its task ends. `dropUploads` drops the files that wait for the server and belong to nobody who stays,
    /// and returns how many there were. `lost` gets that number when it is not zero.
    public func run(
        dropUploads: @Sendable (Set<Kept>) async -> Int, lost: @Sendable (Int) async -> Void
    ) async {
        folders.deleteRemoved()
        var retention = Retention()
        for await state in await connections.updates() {
            guard let kept = retention.kept(after: state) else { continue }
            // The files of the uploads are in the folders, so the uploads go first.
            let count = await dropUploads(kept)
            // What could not be deleted goes the next time, at the latest when somebody signs in.
            try? folders.keepOnly(kept)
            if count > 0 { await lost(count) }
        }
    }
}
