import Foundation

/// Why a try to bring a file to the server has ended.
struct UploadProblem: Error, Equatable {
    let failure: Failure
    /// The HTTP status, when the server has answered.
    var status: Int?
    /// Whether the server can have received the request.
    var hasLeft = true
}

/// One try to bring a file to the server.
struct UploadTry: Sendable {
    var record: UploadRecord
    let asset: URL
    /// The files on the server that belong to other uploads.
    let taken: Set<String>
    let now: @Sendable () -> Date
    /// Stores what a step has found out before the next step begins. The app can end between any two of them.
    let save: @Sendable (UploadRecord) async throws -> Void
}

extension Connection {
    /// Brings a file to the server and attaches it there. A step that an earlier try has done is not done again.
    ///
    /// All of it belongs to the sign-in `start`. When that one is over, this ends with `Failure.expired`, also when
    /// somebody else is signed in on this connection by then.
    func bring(_ upload: UploadTry, as start: SignedIn) async throws {
        calls.begin()
        defer { calls.end() }
        var upload = upload
        // Issue #3501 adds the import. A backup must not end up as a file of the inventory.
        guard !upload.record.target.isBackup else { throw Failure.unexpected }
        if upload.record.sent == nil, let tried = upload.record.tried {
            upload.record.sent = try await arrivedCopy(of: upload, tried: tried, as: start)
        }
        if upload.record.sent == nil { upload.record.sent = try await send(&upload, as: start) }
        guard let file = upload.record.sent else { throw Failure.unexpected }
        // Once the file is attached, nothing on the server tells that it is the one of this upload.
        try await upload.save(upload.record)
        do {
            try await attach(file, of: upload.record, as: start)
        } catch let problem as UploadProblem where problem.status == 404 {
            // Somebody has deleted the file in the meantime, so the next try sends it again.
            upload.record.sent = nil
            try? await upload.save(upload.record)
            throw problem
        }
    }

    /// The id of the copy that an earlier try has left on the server.
    private func arrivedCopy(of upload: UploadTry, tried: Date, as start: SignedIn) async throws -> String? {
        let sha256 = try await ArrivedFile.sha256(of: upload.asset)
        let pageSize = PageSize.whole
        var number = 0
        var hasMore = true
        while hasMore {
            number += 1
            let answer = try await step(
                OneItem.files, [upload.record.target.inventory], as: start,
                query: [
                    URLQueryItem(name: "page", value: String(number)),
                    URLQueryItem(name: "limit", value: String(pageSize))
                ]
            )
            var files: [ArrivedFile] = []
            for row in try answer.rows() { files.append(try ArrivedFile(row)) }
            if let copy = ArrivedFile.copy(in: files, sha256: sha256, tried: tried, taken: upload.taken) {
                return copy
            }
            hasMore = number * pageSize < answer["meta"]["total"].int ?? 0
                && files.last?.isOlder(than: tried) == false
        }
        return nil
    }

    /// Returns the id that the file gets on the server.
    private func send(_ upload: inout UploadTry, as start: SignedIn) async throws -> String {
        let record = upload.record
        let form = try await MultipartForm.write([
            UploadFile(upload.asset, name: record.title, mimeType: record.mimeType)
        ])
        defer { form.remove() }
        let isFirst = record.tried == nil
        if isFirst {
            // From here on the server can have the file, whatever this try ends with.
            upload.record.tried = upload.now()
            try await upload.save(upload.record)
        }
        do {
            return try await step(UploadCalls.send, [record.target.inventory], as: start, body: .form(form))
                .needed("id")
        } catch let problem as UploadProblem where isFirst && !problem.hasLeft {
            upload.record.tried = nil
            try? await upload.save(upload.record)
            throw problem
        }
    }

    /// The server takes the same attachment twice without an error.
    private func attach(_ file: String, of upload: UploadRecord, as start: SignedIn) async throws {
        let target = upload.target
        guard let entity = target.entity else { return }
        do {
            _ = try await step(
                UploadCalls.attach, [target.inventory, file], as: start,
                body: .json([
                    "data": [
                        "type": "file-links",
                        "attributes": [
                            "entity_type": .text(target.kind.rawValue), "entity_id": .text(entity),
                            "meta": .text(upload.group.rawValue)
                        ]
                    ]
                ])
            )
        } catch let problem as UploadProblem where problem.failure == .invalidFields {
            // The item or the place is gone. There is nothing that a person could correct.
            throw UploadProblem(failure: .missing, status: problem.status)
        }
        guard upload.group == .files, upload.isPhoto, upload.isDocument else { return }
        do {
            _ = try await step(
                UploadCalls.change, [target.inventory, file], as: start,
                body: .json([
                    "data": ["type": "files", "id": .text(file), "attributes": ["category": "documents"]]
                ])
            )
        } catch let problem as UploadProblem where problem.failure == .invalidFields {
            // Up to version 0.10.0 the server cannot change the category alone. The file is there all the same.
        }
    }

    private func step(
        _ operation: APIOperation, _ parameters: [String], as start: SignedIn, query: [URLQueryItem] = [],
        body: Call.Body = .empty
    ) async throws -> JSONValue {
        let url = try endpoint.api(operation, parameters, query: query)
        var call = Call(method: operation.method, url: url, body: body)
        if case .form = body { call.patience = .upload(recognizes: false) }
        do {
            return try await authorized(as: start) { session in
                call.headers = headers(for: call.method, as: session)
                let answer = try await transport.send(call)
                // This is the failure for which `authorized` renews the session.
                if answer.failure == .credentials, !answer.isSuccess { throw Failure.credentials }
                guard answer.isSuccess else {
                    throw UploadProblem(failure: answer.failure, status: answer.response.statusCode)
                }
                return try answer.content()
            }
        } catch Unanswered.failed(let failure, let hasLeft) {
            throw UploadProblem(failure: failure, hasLeft: hasLeft)
        } catch is Unanswered {
            throw CancellationError()
        } catch Failure.credentials {
            // The text of that failure is about signing in.
            throw Failure.unexpected
        }
    }
}

extension UploadRecord {
    /// The group in which the page of an item or a place shows the file.
    fileprivate enum Group: String {
        case images, documents, files
    }

    fileprivate var isPhoto: Bool { mimeType.hasPrefix("image/") }

    /// An item keeps its documents apart, so the server files a photo of one there by itself. A place has one set of
    /// files next to its pictures.
    fileprivate var group: Group {
        if isPhoto, !isDocument { return .images }
        return target.kind == .commodity ? .documents : .files
    }
}
