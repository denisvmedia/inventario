import Testing

@testable import InventarioApp
@testable import InventarioCore

@Suite(.timeLimit(.minutes(5)))
struct PlaceFilesTests {
    private let service = StubPlaces()

    private func files(_ count: Int) throws -> [InventarioCore.Attachment] {
        try (1...count).map { try .sample("\($0)", links: [("area", "kitchen")]) }
    }

    private func model(_ files: [InventarioCore.Attachment]) async throws -> (PlaceFiles, Workspace) {
        service.change { $0.files = files }
        let workspace = try await Workspace.sample()
        return (PlaceFiles(.area, "kitchen", in: workspace, service: service), workspace)
    }

    @Test
    func aReloadHasAsManyPagesAsThereWere() async throws {
        let (model, _) = try await model(files(5))
        await model.load(0)
        #expect(model.rows?.map(\.id) == ["1", "2"])
        #expect(model.hasMore)
        #expect(model.isNearEnd("2"))
        await model.loadMore()
        #expect(model.rows?.map(\.id) == ["1", "2", "3", "4"])

        // A page that comes back into sight does not load again.
        await model.load(0)
        #expect(service.now.pages == [1, 2])
        await model.load(1)
        #expect(service.now.pages == [1, 2, 1, 2])
        #expect(model.rows?.count == 4)
        await model.loadMore()
        #expect(model.rows?.count == 5)
        #expect(!model.hasMore)
        await model.loadMore()
        #expect(service.now.pages == [1, 2, 1, 2, 3])
    }

    /// The rows in sight have asked for the next page already, and they do not ask a second time.
    @Test
    func aReloadBringsTheNextPageThatHasFailed() async throws {
        let (model, workspace) = try await model(files(5))
        await model.load(0)
        service.change { $0.failure = .network }
        await model.loadMore()
        #expect(model.nextFailure == .network)
        #expect(model.rows?.count == 2)
        #expect(workspace.isWaitingForNetwork)

        service.change { $0.failure = nil }
        await model.load(1)

        #expect(model.nextFailure == nil)
        #expect(model.rows?.count == 4)
    }

    @Test
    func aFailedReloadKeepsTheFiles() async throws {
        let (model, _) = try await model(files(1))
        await model.load(0)
        service.change { $0.failure = .server }
        await model.load(1)

        #expect(model.failure == .server)
        #expect(model.rows?.count == 1)
        #expect(!model.isLoading)

        service.change { $0.failure = nil }
        await model.load(1)
        #expect(model.failure == nil)
    }

    /// The person can change to another part of the page before the answer is there.
    @Test
    func aCanceledLoadIsNotTheEnd() async throws {
        let (model, _) = try await model(files(1))
        let gate = Gate()
        service.change { $0.before = { await gate.wait() } }
        let load = Task { await model.load(0) }
        try await wait { service.now.pages == [1] }
        load.cancel()
        gate.open()
        await load.value
        #expect(!model.isLoading)
        #expect(model.rows == nil)

        await model.load(0)
        #expect(model.rows?.count == 1)
    }

    /// The names under a file are its other owners, not this place.
    @Test
    func thePlaceItselfIsNoOwnerWorthNaming() async throws {
        let (model, _) = try await model([])
        let file = try InventarioCore.Attachment.sample(
            "1", links: [("area", "kitchen"), ("location", "kitchen"), ("commodity", "7")]
        )

        #expect(model.others(of: file).map(\.id) == ["location-kitchen", "commodity-7"])
    }

    @Test
    func aRemovalTellsWhatWentWrongInABanner() async throws {
        let (model, workspace) = try await model(files(1))
        let (banners, file) = (Banners(), try files(1)[0])
        service.change { $0.failure = .forbidden }
        model.acts.unlink(file, banners: banners)
        try await wait { model.acts.busy.isEmpty }
        #expect(banners.current?.text == Failure.forbidden.text)
        #expect(workspace.version == 0)

        service.change { $0.failure = nil }
        model.acts.unlink(file, banners: banners)
        try await wait { model.acts.busy.isEmpty }
        #expect(service.now.changes == [.unlinked("1", .area, "kitchen")])
        #expect(workspace.version == 1)
    }
}
