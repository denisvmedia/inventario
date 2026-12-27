import Synchronization
import Testing

@testable import InventarioApp
@testable import InventarioCore

private nonisolated struct Answers {
    var asked: [String] = []
    var failures: [Failure?] = []
    /// Runs before the next answer.
    var hold: (@Sendable () async -> Void)?
}

@Suite(.timeLimit(.minutes(1)))
struct FileChoicesTests {
    /// Every page has two files, whose names tell the search and the page.
    private nonisolated final class Server: FileChoiceService {
        let state = Mutex(Answers())

        func attachableFiles(
            in inventory: Inventory, search: String, page: Int
        ) async throws -> Page<InventarioCore.Attachment> {
            let (failure, hold) = state.withLock { state in
                state.asked.append("\(search):\(page)")
                defer { state.hold = nil }
                return (state.failures.isEmpty ? nil : state.failures.removeFirst(), state.hold)
            }
            await hold?()
            if let failure { throw failure }
            let files = try ["a", "b"].map { name in
                try InventarioCore.Attachment(["id": .text("\(search)-\(page)-\(name)"), "attributes": [:]])
            }
            return Page(entries: files, hasMore: page < 3, total: 6)
        }

        func attach(_ file: InventarioCore.Attachment, to target: UploadTarget) async throws {}

        var asked: [String] { state.withLock { $0.asked } }
        func fail(_ failures: Failure?...) { state.withLock { $0.failures = failures } }
        func hold(_ hold: @escaping @Sendable () async -> Void) { state.withLock { $0.hold = hold } }
    }

    private let server = Server()

    private func choices() -> FileChoices {
        FileChoices(in: .sample("home"), service: server, pause: .milliseconds(20))
    }

    @Test
    func theNextPageComesWithTheLastRows() async {
        let choices = choices()
        choices.load()
        await choices.settled()
        #expect(choices.rows?.map(\.id) == ["-1-a", "-1-b"])

        choices.showed("-1-b")
        choices.showed("-1-a")
        await choices.settled()

        #expect(server.asked == [":1", ":2"])
        #expect(choices.rows?.count == 4)
        choices.showed("-2-b")
        await choices.settled()
        #expect(!choices.hasMore)
        choices.loadMore()
        #expect(server.asked.count == 3)
    }

    @Test
    func theSearchWaitsForThePersonToPause() async {
        let choices = choices()
        choices.load()
        await choices.settled()

        for text in ["b", "bi", "bik", "bik "] { choices.search = text }
        #expect(choices.rows?.count == 2, "The old rows stay until the new ones are there")
        await choices.settled()

        #expect(server.asked == [":1", "bik:1"])
        #expect(choices.rows?.map(\.id) == ["bik-1-a", "bik-1-b"])
    }

    /// The answer to an earlier search can come after that of the next one.
    @Test
    func anOldAnswerChangesNothing() async throws {
        let choices = choices()
        let hold = Hold()
        server.hold(hold.wait)
        choices.load()
        try await wait { server.asked == [":1"] }

        choices.search = "bike"
        await choices.settled()
        hold.end()
        try await Task.sleep(for: .milliseconds(50))

        #expect(choices.rows?.map(\.id) == ["bike-1-a", "bike-1-b"])
        #expect(!choices.isLoading)
    }

    @Test
    func aFailureKeepsWhatIsThere() async {
        let choices = choices()
        server.fail(.network)
        choices.load()
        await choices.settled()
        #expect(choices.failure == .network)
        #expect(choices.rows == nil)

        choices.load()
        await choices.settled()
        #expect(choices.failure == nil)
        server.fail(.server)
        choices.loadMore()
        await choices.settled()
        #expect(choices.nextFailure == .server)
        #expect(choices.rows?.count == 2)

        choices.loadMore()
        await choices.settled()
        #expect(choices.nextFailure == nil)
        #expect(choices.rows?.count == 4)
    }
}
