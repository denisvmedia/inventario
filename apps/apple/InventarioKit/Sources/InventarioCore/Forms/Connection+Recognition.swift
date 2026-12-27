import Foundation

extension Connection {
    /// Finds out which products are on the files of a form. The answer can take two minutes, and an empty one means
    /// that there is nothing to recognize.
    public func recognize(_ form: ItemForm, _ errand: FormErrand) async throws -> [ScannedProduct] {
        let start = try current()
        calls.begin()
        defer { calls.end() }
        let copies = try await ScanCopies.make(of: form.files, at: errand.copy)
        defer { copies.remove() }
        let body = try await MultipartForm.write(copies.files)
        defer { body.remove() }
        return ScannedProduct.products(
            in: try await scan(Scans.recognize, errand.inventory, as: start, body: .form(body))
        )
    }

    /// Sends the files of a form, and lets the server prepare a draft for each product on them. Returns the id of the
    /// review. After a failure, the next try with the last form of `errand.keep` goes on where this one has stopped.
    public func startReview(of form: ItemForm, _ errand: FormErrand) async throws -> String {
        let start = try current()
        calls.begin()
        defer { calls.end() }
        for file in form.files where file.attachment == nil {
            let size = try? errand.copy(file.id).resourceValues(forKeys: [.fileSizeKey]).fileSize
            guard size ?? 0 <= ScanLimit.bytesOfFile else { throw Failure.tooLarge }
        }
        var form = form
        // They belong to no item. The drafts get them.
        let nowhere = UploadTarget(owner: errand.owner, inventory: errand.inventory.slug)
        for file in form.files where file.sent == nil {
            try await bring(file, of: &form, to: nowhere, errand, as: start)
            try await errand.keep(form)
        }
        let files = form.files.compactMap(\.sent)
        // The server reads this many files together.
        let sources = stride(from: 0, to: files.count, by: ScanLimit.files).map { first in
            JSONValue.object(["file_ids": JSONValue(Array(files[first...].prefix(ScanLimit.files)))])
        }
        let answer = try await scan(
            Scans.startReview, errand.inventory, as: start,
            body: .json([
                "data": [
                    "type": "intake_sessions",
                    // With the same key, the server starts one review however often it is asked.
                    "attributes": ["client_key": .text(form.draftKey), "sources": .list(sources)]
                ]
            ])
        )
        return try answer["data"].needed("id")
    }

    /// The status says more here than in other places.
    private func scan(
        _ operation: APIOperation, _ inventory: Inventory, as start: SignedIn, body: Call.Body
    ) async throws -> JSONValue {
        do {
            return try await step(operation, [inventory.slug], as: start, body: body, recognizes: true)
        } catch let problem as UploadProblem {
            throw switch problem.status {
            case 503: Failure.scanUnavailable
            case 415, 422, 502, 504: Failure.scanFailed
            // The queue of the inventory is full.
            case 409: Failure.rateLimited
            default: problem.failure
            }
        }
    }
}
