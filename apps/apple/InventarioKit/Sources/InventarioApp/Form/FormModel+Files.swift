import Foundation
import InventarioCore

/// The photos and documents of a form.
extension FormModel {
    /// Adds what the person has picked. The app needs a copy of each, because the access to the originals ends.
    func add(_ files: [PickedFile]) {
        guard !files.isEmpty else { return }
        fileFailure = nil
        submission.reset()
        let ids = files.map { _ in UUID() }
        copying += ids
        let time = BackgroundTime()
        copies = Task { [before = copies] in
            await before?.value
            for (id, file) in zip(ids, files) { await add(file, as: id) }
            if isOver {
                // The form was discarded in the meantime.
                copy.remove()
            } else {
                recognizeNewFiles()
            }
            time.end()
        }
    }

    private func add(_ file: PickedFile, as id: FormFile.ID) async {
        guard copying.contains(id) else { return }
        let work = Task { [copy] in try await file.stage(at: try copy.newFile(id), .shown) }
        copyWork[id] = work
        let result = await work.result
        copyWork[id] = nil
        guard copying.contains(id), !isOver else {
            try? FileManager.default.removeItem(at: copy.file(id))
            return
        }
        switch result {
        case .success(let staged):
            form?.files.append(FormFile(id: id, staged))
            // The original can go when the form on the device has the copy.
            if let form, (try? await copy.store(form, view)) != nil { file.taken() }
        case .failure(let error): fileFailure = error as? Failure ?? .storage
        }
        copying.removeAll { $0 == id }
    }

    /// Stops the copy of a file, for example of one that takes long to come from iCloud. That is possible also while a
    /// save waits for it.
    func stopCopying(_ id: FormFile.ID) {
        copying.removeAll { $0 == id }
        copyWork[id]?.cancel()
    }

    /// Adds a file that is on the server already.
    func add(_ file: Attachment) {
        guard form?.files.contains(where: { $0.attachment?.id == file.id }) == false else { return }
        fileFailure = nil
        submission.reset()
        form?.files.append(FormFile(file))
    }

    func remove(_ file: FormFile) {
        guard !isBusy else { return }
        form?.files.removeAll { $0.id == file.id }
        copy.remove(file)
        submission.reset()
        if case .file = refusal { refusal = nil }
        if form?.files.contains(where: \.isScannable) == false { stopRecognition() }
    }
}
