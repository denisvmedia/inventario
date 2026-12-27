import Foundation

/// A piece of work that the server could not finish, such as the preview of a photo.
public struct FailedJob: Sendable, Equatable, Identifiable {
    public let id: String
    let kind: String
    /// Names what the work was about, such as the title of a file.
    public let title: String
    public let error: String
    public let time: Date?
    public let canRetry: Bool

    public init(id: String, kind: String, title: String, error: String, time: Date?, canRetry: Bool) {
        self.id = id
        self.kind = kind
        self.title = title
        self.error = error
        self.time = time
        self.canRetry = canRetry
    }
}

extension FailedJob: WireModel {
    enum Field: String, CaseIterable {
        case title, error
        case kind = "job_type"
        case time = "failed_at"
        case canRetry = "retryable"
    }

    static let schemas = [WireSchema("apiserver.FailedJobView", Field.allCases)]

    init(_ row: JSONValue) throws(Failure) {
        let data = row["attributes"]
        self.init(
            id: try row.needed("id"), kind: data[Field.kind].text, title: data[Field.title].text,
            error: data[Field.error].text, time: data[Field.time].moment, canRetry: data[Field.canRetry].flag ?? false
        )
    }
}

extension Connection {
    /// The newest failure is the first.
    public func failedJobs(of inventory: Inventory) async throws -> [FailedJob] {
        try await whole(FailedJobs.list, in: inventory, count: "total", read: FailedJob.init)
    }

    /// The server puts the work back into its queue, and it leaves the list.
    public func retry(_ job: FailedJob, of inventory: Inventory) async throws {
        do {
            _ = try await api(FailedJobs.retry, inventory.slug, job.kind, job.id)
        } catch Failure.missing {
            // Somebody else has started it again already.
        }
    }
}
