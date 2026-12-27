import InventarioCore
import Observation

/// What the choice of an existing file asks the server for.
protocol FileChoiceService: Sendable {
    func attachableFiles(in inventory: Inventory, search: String, page: Int) async throws -> Page<Attachment>
    func attach(_ file: Attachment, to target: UploadTarget) async throws
}

extension Connection: FileChoiceService {}

/// The files on the server that a search has found so far.
@Observable
final class FileChoices {
    /// What the person has typed. The server is asked when they pause.
    var search = "" {
        didSet {
            guard search.trimmingCharacters(in: .whitespacesAndNewlines) != asked else { return }
            load()
        }
    }
    /// Nil before the first answer.
    private(set) var rows: [Attachment]?
    private(set) var hasMore = false
    private(set) var failure: Failure?
    /// Why the next page is missing. The rows before it stay.
    private(set) var nextFailure: Failure?
    private(set) var isLoading = false

    /// The text of the last search.
    @ObservationIgnored private var asked: String?
    @ObservationIgnored private var pages = 0
    /// When one of these rows comes into sight, the next page is due.
    @ObservationIgnored private var tail: Set<Attachment.ID> = []
    @ObservationIgnored private var work: Task<Void, Never>?
    @ObservationIgnored private let inventory: Inventory
    @ObservationIgnored private let service: any FileChoiceService
    @ObservationIgnored private let pause: Duration

    private static let margin = 10

    init(in inventory: Inventory, service: any FileChoiceService, pause: Duration = .milliseconds(250)) {
        self.inventory = inventory
        self.service = service
        self.pause = pause
    }

    /// Loads the first page. The rows of the last search stay until it is there.
    func load() {
        let text = search.trimmingCharacters(in: .whitespacesAndNewlines)
        let waits = asked != nil && !text.isEmpty
        asked = text
        failure = nil
        nextFailure = nil
        isLoading = true
        work?.cancel()
        work = Task { [pause] in
            if waits, (try? await Task.sleep(for: pause)) == nil { return }
            await ask(for: 1, text)
        }
    }

    /// Loads the next page when `row` is one of the last ones.
    func showed(_ row: Attachment.ID) {
        if tail.contains(row) { loadMore() }
    }

    func loadMore() {
        guard hasMore, !isLoading, let asked else { return }
        nextFailure = nil
        isLoading = true
        work = Task { await ask(for: pages + 1, asked) }
    }

    /// Returns when nothing is on its way.
    func settled() async {
        while let current = work {
            await current.value
            if current == work { return }
        }
    }

    private func ask(for number: Int, _ text: String) async {
        do {
            let page = try await service.attachableFiles(in: inventory, search: text, page: number)
            guard !Task.isCancelled else { return }
            let old = number == 1 ? [] : rows ?? []
            // A file can move to another page between two requests, and then it comes twice.
            let rows = old + page.entries.filter { file in !old.contains { $0.id == file.id } }
            self.rows = rows
            hasMore = page.hasMore
            pages = number
            tail = hasMore ? Set(rows.suffix(Self.margin).map(\.id)) : []
        } catch {
            guard !Task.isCancelled else { return }
            let reason = error as? Failure ?? .unexpected
            if number == 1 { failure = reason } else { nextFailure = reason }
        }
        isLoading = false
    }
}
