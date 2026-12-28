import Testing

@testable import InventarioApp
@testable import InventarioCore

@Suite(.timeLimit(.minutes(5)))
struct FileListTests {
    private let service = StubFileServer()

    private func list(
        _ count: Int, kept: FileList.Kept? = nil, clock: any Clock<Duration> = HastyClock()
    ) throws -> FileList {
        let files = try (0..<count).map { try InventarioCore.Attachment.sample("\($0)") }
        service.change { $0.files = files }
        return FileList(kept: kept, in: .sample("home"), service: service, clock: clock)
    }

    private func load(_ list: FileList, version: Int = 0) async {
        await list.load(FileList.Request(query: list.query, version: version))
    }

    @Test
    func aPageHasThirtyFilesAndAReloadAsManyAsThereWere() async throws {
        let list = try list(100)
        await load(list)
        #expect(list.rows?.count == 30)
        #expect(await list.pages.loadMore()?.count == 30)
        await load(list, version: 1)
        #expect(list.rows?.count == 90)
        #expect(service.now.requests.map(\.size) == [30, 30, 90])
        // A list that comes back into sight does not load again.
        await load(list, version: 1)
        #expect(service.now.requests.count == 3)
    }

    @Test
    func onlyTypingWaits() async throws {
        // Its waits never end, so nothing loads after typing.
        let list = try list(3, clock: PatientClock())
        await load(list)
        list.change { $0.kind = .documents }
        await load(list)
        #expect(service.now.requests.last?.query.kind == .documents)

        list.change { $0.search = "bi" }
        let typing = Task { await load(list) }
        try? await Task.sleep(for: .milliseconds(50))
        #expect(service.now.requests.count == 2)
        typing.cancel()
        await typing.value
    }

    // MARK: - The selection

    /// An action must not change a file that is out of sight. The person goes on selecting among the new ones.
    @Test
    func anotherQuestionClearsTheSelection() async throws {
        let list = try list(3)
        await load(list)
        list.selection.begin(with: "1")
        list.change { $0.kind = .images }
        #expect(list.selection.isActive)
        #expect(list.selection.ids.isEmpty)
        #expect(list.beginnings == 1)
    }

    @Test
    func aReloadKeepsTheSelectionWithoutTheFilesThatAreGone() async throws {
        let list = try list(3)
        await load(list)
        list.selection.begin(with: "1")
        list.selection.toggle("2")
        let rest = try [InventarioCore.Attachment.sample("0"), .sample("2")]
        service.change { $0.files = rest }
        await load(list, version: 1)
        #expect(list.selection.ids == ["2"])
        #expect(list.selected.map(\.id) == ["2"])

        // Without an answer nobody knows what is gone.
        service.change { $0.failure = .network }
        await load(list, version: 2)
        #expect(list.selection.ids == ["2"])
    }

    // MARK: - The tab

    @Test
    func aTapOnTheOpenTabGoesBackStepByStep() throws {
        let list = try list(3)
        list.change { $0.search = "a" }
        list.selection.begin(with: "1")
        list.returnToStart()
        #expect(!list.selection.isActive)
        #expect(list.isNarrowed)
        list.returnToStart()
        #expect(!list.isNarrowed)
        #expect(list.returns == 0)
        list.returnToStart()
        #expect(list.returns == 1)
    }

    @Test
    func theListComesBackAfterARestart() async throws {
        let first = try list(100)
        first.change { ($0.search, $0.kind, $0.tags) = ("a", .documents, ["receipt"]) }
        await load(first)
        await first.pages.loadMore()
        let sight = ListSight()
        sight.enter("40")
        first.place.settle(sight, at: .top)
        try await wait { !sight.items.isEmpty }
        first.selection.begin(with: "41")

        let second = try list(100, kept: FileList.kept(first.kept))
        #expect(second.selection.isActive)
        await load(second)
        #expect(second.query == first.query)
        #expect(second.takeAwaited() == "40")
        #expect(second.selection.ids == ["41"])
    }

    @Test(arguments: [nil, "", "{", "[]"])
    func anythingElseIsNoList(text: String?) {
        #expect(FileList.kept(text) == nil)
    }

    // MARK: - The chip for the tags

    @Test
    func theChipNamesTheOnlyTag() async throws {
        let list = try list(0)
        service.change { $0.tags = .success([.sample("receipt", "Receipt")]) }
        await list.loadTags()
        #expect(list.tagText == "Tags")
        list.change { $0.tags = ["receipt"] }
        #expect(list.tagText == "Receipt")
        list.change { $0.tags = ["gone"] }
        #expect(list.tagText == "gone")
        list.change { $0.tags = ["gone", "receipt"] }
        #expect(list.tagText == "Tags: 2")

        service.change { $0.tags = .failure(.network) }
        await list.loadTags()
        #expect(list.tags.count == 1)
    }
}
