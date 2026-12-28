import Foundation

@testable import InventarioCore

/// The files of a person that wait for a server. The server gives the answers that the test has lined up.
final class UploadBench: Sendable {
    /// Its checksum is in `sum`.
    static let picture = "picture"
    static let sum = "2cea274d0bedc39ec4ab6ba9e59ec889e3ed6fb56a1cf088a64d9b383378dc97"
    static let owner = DataOwner(scope: "scope", account: "user")

    let folder: Folder
    let server: StubServer
    let store = TestStore()
    let connections: Connections
    let clock = TestClock()
    private let answers: Watched<[Reply]>

    init(session: Session? = .sample(), _ answers: Reply...) async throws {
        folder = try Folder()
        let line = Watched(answers)
        self.answers = line
        server = try await StubServer { _ in line.change { $0.isEmpty ? .status(418) : $0.removeFirst() } }
        connections = try await .sample(server, session: session, store: store)
    }

    /// The queue of an app that starts now, with what an earlier one has left on the disk.
    func open(now: @escaping @Sendable () -> Date = { Date() }) -> UploadQueue {
        UploadQueue(connections, folders: folder.accounts, clock: clock, now: now)
    }

    func answer(_ replies: Reply...) {
        answers.change { $0 += replies }
    }

    /// The last parts of the paths that the server was asked for since the request with the number `first`.
    func paths(from first: Int = 0) -> [String] {
        server.requests.dropFirst(first).map { request in
            let path = request.target.prefix { $0 != "?" }.split(separator: "/")
            return path.suffix(path.last == "files" ? 1 : 2).joined(separator: "/")
        }
    }

    /// Everything that the app keeps for its uploads.
    var stored: [String] {
        get throws {
            try folder.accounts.existing("uploads", in: .lasting).flatMap(Folder.names)
        }
    }

    func photo(isDocument: Bool = false, _ content: String = picture) throws -> StagedFile {
        let file = folder.file("photo-\(UUID().uuidString)")
        try Data(content.utf8).write(to: file)
        return StagedFile(file, title: "Bike.jpg", mimeType: "image/jpeg", isDocument: isDocument)
    }
}

extension UploadTarget {
    static let item = UploadTarget(owner: UploadBench.owner, inventory: "home", entity: "item-1")

    static func to(
        _ entity: String, _ kind: Kind = .commodity, of owner: DataOwner = UploadBench.owner
    ) -> UploadTarget {
        UploadTarget(owner: owner, inventory: "home", entity: entity, kind: kind)
    }
}

extension UploadQueue {
    /// Adds files and waits until the queue has tried them.
    func send(_ files: StagedFile..., to target: UploadTarget = .item) async -> [Failure] {
        let failures = await add(files, to: target)
        await settled()
        return failures
    }

    /// Asks for another try of everything and waits for its end.
    func retryAll() async {
        load()
        retry(Set(uploads.map(\.id)))
        await settled()
    }

    func resumeAll() async {
        await resume()
        await settled()
    }

    var uploads: [Upload] {
        load()
        return entries.map {
            Upload(
                id: $0.record.id, target: $0.record.target, failure: $0.failure,
                triesAgain: $0.again != nil, paused: $0.paused
            )
        }
    }

    var failures: [Failure?] { uploads.map(\.failure) }
    var records: [UploadRecord] { entries.map(\.record) }
}

extension Reply {
    static func uploaded(_ id: String = "file-1") -> Reply {
        .status(201, #"{"id": "\#(id)", "type": "files", "attributes": {"mime_type": "image/jpeg"}}"#)
    }

    /// A list with files that have the content of `UploadBench.picture`.
    static func files(_ rows: String..., total: Int = 0) -> Reply {
        .json(#"{"data": [\#(rows.joined(separator: ","))], "meta": {"total": \#(total)}}"#)
    }

    static func row(
        _ id: String, sum: String = UploadBench.sum, at added: Date = Date(), links: String = ""
    ) -> String {
        """
        {"id": "\(id)", "type": "files", "attributes": {"sha256": "\(sum)", "links": [\(links)],
         "created_at": "\(added.formatted(.iso8601))"}}
        """
    }
}
