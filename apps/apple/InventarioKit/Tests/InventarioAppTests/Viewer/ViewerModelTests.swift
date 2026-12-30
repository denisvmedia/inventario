import Foundation
import Testing

@testable import InventarioApp
@testable import InventarioCore

@Suite(.timeLimit(.minutes(5)))
struct ViewerModelTests {
    let store = StubViewerFiles()
    private let writer = StubViewerWriter()
    let banners = Banners()

    func viewer(
        _ files: [InventarioCore.Attachment], start: Int = 0, item: Item.ID? = "1", role: Role = .owner,
        cover: String? = nil
    ) async throws -> (model: ViewerModel, workspace: Workspace) {
        let workspace = try await Workspace.sample(role: role)
        if let item, let cover { workspace.items.covers[item] = cover }
        let model = ViewerModel(
            files, start: start, item: item, in: workspace, banners: banners, store: store, service: writer
        )
        return (model, workspace)
    }

    func photo(_ id: String, linkedTo item: String = "1") throws -> InventarioCore.Attachment {
        try .sample(id, kind: "images", title: "Photo \(id)", links: [("commodity", item)])
    }

    func document(_ id: String) throws -> InventarioCore.Attachment {
        try .sample(id, type: "application/pdf", kind: "documents", title: "Paper", links: [("commodity", "1")])
    }

    func told(_ text: LocalizedStringResource) -> Bool { banners.current?.text.key == text.key }

    @Test
    func theDocumentStartsBelowTheSystemAndTheMeasuredTitle() async throws {
        let (model, _) = try await viewer([document("a"), document("b")])
        model.safeArea.top = 62
        #expect(model.covered.top == 62 + ViewerBars.minimumHeight)
        model.barHeight = 106
        #expect(model.covered.top == 168)
        model.turn(to: 1)
        #expect(model.covered.top == 168)
        model.barHeight = ViewerBars.minimumHeight
        #expect(model.covered.top == 62 + ViewerBars.minimumHeight)
    }

    // MARK: - The menu

    @Test
    func aWriterCanChangeWhatBelongsToTheItem() async throws {
        let files = [try photo("a"), try photo("b"), try document("c")]
        let (model, _) = try await viewer(files, cover: "a")

        // The cover is the cover already.
        #expect(model.menu == [.save, .openElsewhere, .unlink])
        model.turn(to: 1)
        #expect(model.menu == [.save, .openElsewhere, .setCover, .unlink])
        model.turn(to: 2)
        #expect(model.menu == [.save, .openElsewhere, .unlink])
    }

    /// The server takes only a file from the photos of an item for its cover.
    @Test
    func aScanCannotBecomeTheCover() async throws {
        let scan = try InventarioCore.Attachment.sample("a", kind: "documents", links: [("commodity", "1")])
        #expect(try await viewer([scan]).model.menu == [.save, .openElsewhere, .unlink])
    }

    @Test
    func aPersonWhoMayOnlyLookChangesNothing() async throws {
        let (model, _) = try await viewer([try photo("a"), try photo("b")], start: 1, role: .viewer, cover: "a")
        #expect(model.menu == [.save, .openElsewhere])
    }

    @Test
    func aFileThatNoItemHasOpenedLeadsToWhatHasIt() async throws {
        let file = try InventarioCore.Attachment.sample(
            "a", kind: "images", links: [("commodity", "7"), ("export", "1"), ("area", "8"), ("location", "9")]
        )
        let (model, _) = try await viewer([file], item: nil)

        #expect(model.menu == file.owners.map(ViewerModel.Entry.open) + [.save, .openElsewhere])
        #expect(file.owners.map(\.route) == [.item(id: "7"), .place(.area, id: "8"), .place(.location, id: "9")])
    }

    // MARK: - The files

    @Test
    func thePageBelowFollowsTheViewer() async throws {
        let (model, workspace) = try await viewer([try photo("a"), try photo("b"), try document("c")])
        #expect(workspace.items.photos["1"] == "a")
        workspace.items.sources.current = .strip("a")

        model.turn(to: 1)
        #expect(workspace.items.photos["1"] == "b")
        #expect(workspace.items.sources.current == .strip("b"))

        // The strip has no documents, so it stays at the last photo.
        model.turn(to: 2)
        #expect(workspace.items.photos["1"] == "b")
        #expect(workspace.items.sources.current == .strip("b"))

        workspace.items.sources.current = .list("b")
        model.turn(to: 2)
        #expect(workspace.items.sources.current == .list("c"))
    }

    @Test
    func onlyThePhotoAtRestIsLoaded() async throws {
        let (model, _) = try await viewer([try photo("a"), try photo("b"), try photo("c")])
        try await wait { model.page(0).picture?.width == 32 }

        model.turn(to: 1)
        #expect(store.now.calls == ["photo a"])
        model.rest(at: 1)
        try await wait { model.page(1).picture?.width == 32 }

        #expect(model.page(0).picture?.width == 4)
        #expect(store.now.calls == ["photo a", "photo b"])
    }

    @Test
    func theStripIsThereForSeveralPhotosAndNotForADocument() async throws {
        let (model, _) = try await viewer([try photo("a"), try photo("b"), try document("c")])
        #expect(model.hasStrip)
        model.choose(2)
        #expect(model.current == 2)
        #expect(!model.hasStrip)
        #expect(try await !viewer([try photo("a"), try document("c")]).model.hasStrip)
    }

    /// The app can come back without the files that the viewer had.
    @Test
    func aViewerWithoutFilesHasNothing() async throws {
        let (model, _) = try await viewer([])
        #expect(model.file == nil)
        #expect(model.menu.isEmpty)
        model.share()
        model.setCover()
        model.end()
        #expect(!model.isPreparing)
    }

    // MARK: - The bars

    @Test
    func theBarsLeaveForAPhotoThatGetsLarger() async throws {
        let (model, _) = try await viewer([try photo("a"), try photo("b"), try document("c")])
        #expect(model.hasControls)
        model.enlarge(true)
        #expect(!model.hasControls)
        model.enlarge(false)
        #expect(model.hasControls)

        model.enlarge(true)
        model.tap()
        #expect(model.hasControls)
        model.enlarge(false)
        #expect(model.hasControls)

        // A photo that had none before gets none afterward.
        model.tap()
        model.enlarge(true)
        model.enlarge(false)
        #expect(!model.hasControls)

        // The next file starts with them, and a document always has them.
        model.turn(to: 1)
        #expect(!model.hasControls)
        model.rest(at: 1)
        #expect(model.hasControls)
        model.tap()
        model.turn(to: 2)
        #expect(model.hasControls)
    }

    @Test
    func thePlaceOfAPhotoIsEmptyWhileAFingerHasIt() async throws {
        let (model, workspace) = try await viewer([try photo("a")])
        workspace.items.sources.current = .strip("a")

        model.drag(true)
        #expect(!model.hasControls)
        #expect(workspace.items.sources.empty == .strip("a"))
        model.drag(false)
        #expect(model.hasControls)
        #expect(workspace.items.sources.empty == nil)

        model.drag(true)
        model.end()
        #expect(workspace.items.sources.empty == nil)
        #expect(workspace.items.sources.current == nil)
    }

    // MARK: - Changes

    @Test
    func aNewCoverIsToldAndLoadsThePageAgain() async throws {
        let (model, workspace) = try await viewer([try photo("a"), try photo("b")], start: 1, cover: "a")
        let version = workspace.version

        model.setCover()
        try await wait { !model.change.isBusy }

        #expect(writer.calls == ["cover b of 1"])
        #expect(told(.Viewer.coverSet))
        #expect(workspace.version == version + 1)
        #expect(!model.menu.contains(.setCover))
    }

    @Test
    func aRefusedCoverIsTold() async throws {
        let (model, workspace) = try await viewer([try photo("a"), try photo("b")], start: 1, cover: "a")
        writer.refuse(with: .network)
        let version = workspace.version

        model.setCover()
        try await wait { !model.change.isBusy }

        #expect(told(Failure.network.text))
        #expect(workspace.version == version)
        #expect(model.menu.contains(.setCover))
    }

    @Test
    func aRemovedAttachmentClosesTheViewer() async throws {
        let (model, workspace) = try await viewer([try photo("a")])
        let version = workspace.version
        var isClosed = false

        model.unlink { isClosed = true }
        try await wait { !model.change.isBusy }

        #expect(writer.calls == ["unlink a from 1"])
        #expect(isClosed)
        #expect(workspace.version == version + 1)
    }

    @Test
    func anAttachmentThatStaysKeepsTheViewerOpen() async throws {
        let (model, _) = try await viewer([try photo("a")])
        writer.refuse(with: .server)

        model.unlink { Issue.record("The viewer is closed") }
        try await wait { !model.change.isBusy }

        #expect(told(Failure.server.text))
    }
}
