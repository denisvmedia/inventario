import Testing

@testable import InventarioApp
@testable import InventarioCore

@Suite(.timeLimit(.minutes(5)))
struct FileSelectionTests {
    private let service = StubFileServer()

    private struct Bench {
        let list: FileList
        let acts: FileSelectionActs
        let workspace: Workspace
    }

    private func bench(selected: Set<String>) async throws -> Bench {
        let files = try ["1", "2", "3"].map { try InventarioCore.Attachment.sample($0, title: "File \($0)") }
            + [.sample("4", type: "application/xml", links: [("export", "9")])]
        service.change { $0.files = files }
        let workspace = try await Workspace.sample()
        let list = FileList(in: workspace.inventory, service: service, clock: HastyClock())
        await list.load(FileList.Request(query: list.query, version: 0))
        list.selection.begin()
        list.selection.choose(selected)
        return Bench(list: list, acts: FileSelectionActs(list, in: workspace, service: service), workspace: workspace)
    }

    private func changes() -> TagChanges {
        var changes = TagChanges()
        changes.toggle("new")
        for _ in 0..<2 { changes.toggle("old") }
        return changes
    }

    @Test
    func theTagsOfAllSelectedFilesChange() async throws {
        let bench = try await bench(selected: ["3", "1"])
        var ends = 0
        bench.acts.changeTags(changes()) { refusals in
            ends += 1
            #expect(refusals == nil)
        }
        try await wait { !bench.acts.isBusy }
        #expect(ends == 1)
        #expect(service.now.changes == [.tags(["1", "3"], added: ["new"], removed: ["old"])])
        #expect(!bench.list.selection.isActive)
        #expect(bench.workspace.version == 1)
    }

    @Test
    func refusedFilesAreNamedAsThePersonKnowsThem() async throws {
        let bench = try await bench(selected: ["1", "2"])
        let result = ChangeResult(changed: ["1"], refused: [.init(id: "2", name: "Another", reason: .missing)])
        service.change { $0.result = result }
        var refusals: Refusals?
        bench.acts.moveToTrash { refusals = $0 }
        try await wait { !bench.acts.isBusy }
        #expect(refusals?.rows.map(\.name) == ["File 2"])
        #expect(refusals.map { String(localized: $0.title) } == "1 file was not changed")
        #expect(!bench.list.selection.isActive)
    }

    /// The next try is for the files that the server did not get to.
    @Test
    func afterAFailureTheRestStaysSelected() async throws {
        let bench = try await bench(selected: ["1", "2", "3"])
        service.change { $0.result = ChangeResult(changed: ["1"], failure: .network) }
        bench.acts.moveToTrash { _ in Issue.record("It is no end") }
        try await wait { !bench.acts.isBusy }
        #expect(bench.acts.failure == .network)
        #expect(bench.list.selection.isActive)
        #expect(bench.list.selection.ids == ["2", "3"])
        #expect(bench.workspace.version == 1)
    }

    @Test
    func theQuestionKnowsWhetherABackupIsAmongThem() async throws {
        #expect(try await !bench(selected: ["1", "2"]).acts.hasBackups)
        #expect(try await bench(selected: ["1", "4"]).acts.hasBackups)
    }
}
