import Foundation

extension UploadQueue {
    /// Copies what a person has picked, and sends each file as soon as the app has it. The files are in the queue at
    /// once. The result is why some of them could not be copied. They are gone from the queue.
    public func take(
        _ files: [PickedFile], to target: UploadTarget, names: FileName.Defaults
    ) async -> [Failure] {
        await add(files, to: target) { file, copy in
            try await file.stage(at: copy, names)
        } taken: {
            $0.taken()
        }
    }

    /// Takes over files that the app has already. They change their place.
    public func add(_ files: [StagedFile], to target: UploadTarget) async -> [Failure] {
        await add(files, to: target) { file, copy in
            do {
                try FileManager.default.moveItem(at: file.url, to: copy)
            } catch {
                throw Failure.storage
            }
            return file
        }
    }

    private func add<File: Sendable>(
        _ files: [File], to target: UploadTarget, stage: @Sendable (File, URL) async throws -> StagedFile,
        taken: (File) -> Void = { _ in }
    ) async -> [Failure] {
        load()
        let first = (entries.map(\.record.number).max() ?? 0) + 1
        let ids = files.map { _ in UUID() }
        entries += ids.enumerated().map { offset, id in
            Entry(
                record: UploadRecord(
                    id: id, number: first + offset, target: target, title: "", mimeType: "", isDocument: false
                ), continues: true
            )
        }
        tell()
        var failures: [Failure] = []
        for (id, file) in zip(ids, files) {
            do {
                try await take(id, of: target) { try await stage(file, $0) }
                taken(file)
            } catch {
                // Nobody waits for a file that was discarded while it was copied.
                if index(of: id) != nil { failures.append(error as? Failure ?? .storage) }
                discard([id])
            }
        }
        return failures
    }

    private func take(
        _ id: UUID, of target: UploadTarget, stage: (URL) async throws -> StagedFile
    ) async throws {
        guard index(of: id) != nil else { return }
        let staged = try await stage(try store.copy(for: id, of: target.owner))
        guard let index = index(of: id) else { return store.remove(id, of: target.owner) }
        let record = UploadRecord(
            id: id, number: entries[index].record.number, target: target, title: staged.title,
            mimeType: staged.mimeType, isDocument: staged.isDocument
        )
        try store.add(record)
        // The system can stop the batch while a picker is still copying a file.
        entries[index].record = record
        entries[index].stored = record
        entries[index].isStaged = true
        entries[index].isQueued = !entries[index].paused
        tell()
        work()
    }
}
