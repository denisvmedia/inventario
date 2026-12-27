import Foundation

/// An archive with everything that the server knows about the person.
public struct PersonalCopy: Sendable, Equatable, Identifiable {
    public enum State: String, Sendable, CaseIterable {
        case waiting = "pending"
        case running = "in_progress"
        case done = "completed"
        case failed
    }

    public static let mimeType = "application/gzip"

    public let id: String
    public let state: State
    public let requested: Date?
    public let items: Int
    public let bytes: Int

    public init(id: String, state: State, requested: Date?, items: Int, bytes: Int) {
        self.id = id
        self.state = state
        self.requested = requested
        self.items = items
        self.bytes = bytes
    }

    public var isBeingPrepared: Bool { state == .waiting || state == .running }

    /// Such as `inventario-2026-12-24.tar.gz`. The day is the one in the answer of the server.
    public var fileName: String {
        let day = requested?.formatted(.iso8601.year().month().day())
        return ["inventario", day].compactMap(\.self).joined(separator: "-") + ".tar.gz"
    }
}

/// The archives that the server keeps, and when the person can ask for another one.
public struct PersonalCopyList: Sendable, Equatable {
    public let copies: [PersonalCopy]
    /// Nil when there is nothing to wait for.
    public let nextRequest: Date?

    public init(copies: [PersonalCopy], nextRequest: Date?) {
        self.copies = copies
        self.nextRequest = nextRequest
    }

    public var isBeingPrepared: Bool { copies.contains(where: \.isBeingPrepared) }

    /// Whether the server accepts a request now.
    public func allowsRequest(at now: Date) -> Bool { !isBeingPrepared && nextRequest.map { $0 <= now } ?? true }
}

extension PersonalCopyList: WireModel {
    enum Field: String {
        case copies = "exports"
        case nextRequest = "next_request_at"
    }

    static let schemas = [
        WireSchema("apiserver.PersonalDataExportsListResponse", [Field.copies, .nextRequest]),
        WireSchema("apiserver.PersonalDataExportDownloadURLResponse", names: [link])
    ]

    fileprivate static let link = "url"

    init(_ data: JSONValue) throws(Failure) {
        var copies: [PersonalCopy] = []
        for row in data[Field.copies].list { copies.append(try PersonalCopy(row)) }
        self.init(copies: copies, nextRequest: data[Field.nextRequest].moment)
    }
}

extension PersonalCopy: WireModel {
    enum Field: String {
        case id, status
        case requested = "created_at"
        case items = "item_count"
        case bytes = "size_bytes"
    }

    static let schemas = [
        WireSchema("apiserver.PersonalDataExportView", [Field.id, .status, .requested, .items, .bytes])
    ]

    init(_ row: JSONValue) throws(Failure) {
        self.init(
            // A state that this version does not know is neither a file to download nor one to wait for.
            id: try row.needed(Field.id), state: State(rawValue: row[Field.status].text) ?? .failed,
            requested: row[Field.requested].moment, items: row[Field.items].int ?? 0, bytes: row[Field.bytes].int ?? 0
        )
    }
}

extension Connection {
    public func personalCopies() async throws -> PersonalCopyList {
        try PersonalCopyList(try await api(PersonalCopies.list))
    }

    /// Asks the server to prepare an archive, which takes a while.
    public func requestPersonalCopy() async throws {
        _ = try await api(PersonalCopies.request)
    }

    /// Saves an archive in `file`. A download that fails or is canceled leaves no file.
    public func download(_ copy: PersonalCopy, to file: URL) async throws {
        let source = LinkSource(operation: PersonalCopies.link, parameters: [copy.id]) {
            let link = $0[PersonalCopyList.link].text
            return link.isBlank ? nil : link
        }
        _ = try await fetch(PersonalCopies.content, at: nil, or: source, to: Target(file: file), since: current())
        // Not every answer says its length, and the system takes any end of the others for the right one.
        let size = try? file.resourceValues(forKeys: [.fileSizeKey]).fileSize
        if size ?? 0 < copy.bytes {
            try? FileManager.default.removeItem(at: file)
            throw Failure.network
        }
    }
}
