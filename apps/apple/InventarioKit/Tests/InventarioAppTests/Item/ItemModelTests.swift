import Testing

@testable import InventarioApp
@testable import InventarioCore

struct ItemModelTests {
    private func model(
        _ service: StubItemService, opened: ListedItem? = nil, missed: @escaping (Failure) -> Void = { _ in }
    ) -> ItemModel {
        ItemModel("1", opened: opened, in: .sample("home"), service: service, missed: missed)
    }

    @Test
    func thePageBeginsWithTheRowOfTheList() throws {
        let row = try Item.sample("1", ["name": "Old name"]).summary
        let service = StubItemService(.failure(.network))

        #expect(model(service, opened: row).summary?.name == "Old name")
        // The last row that was opened can be one of another item, for example after a restart of the app.
        let other = try Item.sample("2").summary
        #expect(model(service, opened: other).summary == nil)
    }

    @Test
    func aPartThatFailsLeavesTheOthersAlone() async throws {
        let service = StubItemService(.success(try .sample()))
        service.change {
            $0.files = [.failure(.server)]
            $0.documents = .failure(.server)
            $0.care = .failure(.server)
        }
        let model = model(service)

        await model.load(0)

        #expect(model.item?.name == "Bicycle")
        #expect(model.failure == nil)
        #expect(model.partFailures.files == .server)
        #expect(model.partFailures.documents == .server)
        #expect(model.careFailureToShow == .server)
        #expect(!model.isWaitingForCare)
    }

    @Test
    func aReloadThatFailsKeepsWhatWasThere() async throws {
        let service = StubItemService(.success(try .sample()))
        let file = try Attachment.sample("p1")
        let ended = try CareRecord.sample(.loans, ["returned_at": "2026-12-01"], id: "r1")
        let loan = try CareRecord.sample(.loans, id: "r2")
        service.change {
            $0.files = [.success(Page(entries: [file], hasMore: false))]
            $0.care = .success([ended, loan])
        }
        let model = model(service)
        await model.load(0)
        service.change {
            $0.care = .failure(.network)
            $0.item = .failure(.network)
            $0.files = [.failure(.network)]
            $0.documents = .failure(.network)
        }

        await model.load(1)

        #expect(model.item?.name == "Bicycle")
        #expect(model.files == [file])
        #expect(model.failure == .network)
        #expect(!model.isGone)
        #expect(model.openCare == [loan])
        // One row says that the server is out of reach, and not one for each part.
        #expect(model.partFailures.files == nil)
        #expect(model.partFailures.documents == nil)
        #expect(model.careFailureToShow == nil)
    }

    /// Without the item, one row says why there is nothing, and the files must not look as if they still came.
    @Test
    func theFilesStopLoadingWhenTheyFail() async throws {
        let service = StubItemService(.failure(.network))
        service.change { $0.files = [.failure(.network)] }
        let model = model(service, opened: try Item.sample().summary)
        #expect(model.isWaitingForFiles)

        await model.load(0)

        #expect(!model.isWaitingForFiles)
        #expect(model.partFailures.files == nil)
    }

    /// The page loads again when the server is back in reach.
    @Test
    func aPartThatIsMissingIsReported() async throws {
        let service = StubItemService(.success(try .sample()))
        var missed: [Failure] = []
        let model = model(service) { missed.append($0) }

        service.change { $0.files = [.failure(.network)] }
        await model.load(0)
        #expect(missed == [.network])

        service.change {
            $0.files = [.success(Page(entries: [], hasMore: false))]
            $0.documents = .failure(.network)
        }
        await model.load(1)
        #expect(missed == [.network, .network])
    }

    @Test
    func anItemThatIsGoneHasNoPage() async throws {
        let service = StubItemService(.failure(.missing))
        let model = model(service, opened: try Item.sample().summary)

        await model.load(0)
        #expect(model.isGone)

        // Somebody has taken it out of Trash.
        service.change { $0.item = Result { try .sample() }.mapError { _ in .unexpected } }
        await model.load(1)
        #expect(!model.isGone)
        #expect(model.failure == nil)
    }

    /// A page that comes back from under another one must not lose its place to a new load.
    @Test
    func aPageThatIsCompleteLoadsOnceForAVersion() async throws {
        let service = StubItemService(.success(try .sample()))
        let model = model(service)

        await model.load(0)
        await model.load(0)
        #expect(service.now.itemRequests == 1)
        await model.load(1)
        #expect(service.now.itemRequests == 2)

        service.change { $0.files = [.failure(.server)] }
        await model.load(2)
        await model.load(2)
        #expect(service.now.itemRequests == 4)
    }

    @Test
    func allPagesOfFilesAreLoaded() async throws {
        let service = StubItemService(.success(try .sample()))
        let files = try (1...4).map { try Attachment.sample("p\($0)") }
        service.change {
            $0.files = [
                .success(Page(entries: [files[0], files[1]], hasMore: true)),
                .success(Page(entries: [files[1], files[2]], hasMore: true)),
                .success(Page(entries: [files[3]], hasMore: false))
            ]
        }
        let model = model(service)

        await model.load(0)

        #expect(model.files?.map(\.id) == ["p1", "p2", "p3", "p4"])
        #expect(service.now.filePages == [1, 2, 3])
    }

    @Test
    func anEndlessListOfFilesEnds() async throws {
        let service = StubItemService(.success(try .sample()))
        let file = try Attachment.sample("p1")
        service.change { $0.files = [.success(Page(entries: [file], hasMore: true))] }
        let model = model(service)

        await model.load(0)

        #expect(service.now.filePages == Array(1...10))
        #expect(model.files == [file])
    }

    @Test
    func aServerWithoutLinkedDocumentsIsNoFailure() async throws {
        let service = StubItemService(.success(try .sample()))
        service.change { $0.documents = .failure(.missing) }
        let model = model(service)

        await model.load(0)

        #expect(model.documents == nil)
        #expect(model.documentsFailure == nil)
    }
}
