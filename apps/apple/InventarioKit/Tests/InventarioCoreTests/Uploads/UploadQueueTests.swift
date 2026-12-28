import Foundation
import Testing

@testable import InventarioCore

@Suite(.timeLimit(.minutes(5)))
struct UploadQueueTests {
    @Test
    func aFailedFileStaysUntilTheServerHasIt() async throws {
        let bench = try await UploadBench(.status(500))
        let source = try bench.photo()
        let first = bench.open()

        #expect(await first.send(source).isEmpty)

        #expect(await first.failures == [.server])
        #expect(!FileManager.default.fileExists(atPath: source.url.path()), "The queue has taken the file over")

        // The app was closed and opened again.
        let second = bench.open()
        #expect(await second.uploads.map(\.target) == [.item])
        #expect(await second.records.map(\.title) == ["Bike.jpg"])
        bench.answer(.files(), .uploaded(), .status(500))
        await second.retryAll()
        #expect(await second.failures == [.server])
        #expect(bench.paths(from: 1) == ["files", "uploads/file", "file-1/links"])

        // The server has the file, so it is only attached again.
        let third = bench.open()
        bench.answer(.json("{}"))
        await third.retryAll()
        #expect(bench.paths(from: 4) == ["file-1/links"])
        #expect(await third.uploads.isEmpty)
        #expect(try bench.stored.isEmpty, "Nothing stays on the device")
    }

    @Test
    func aLostAnswerDoesNotMakeASecondFile() async throws {
        let bench = try await UploadBench(.hangUp)
        let first = bench.open()
        _ = await first.send(try bench.photo())
        #expect(await first.failures == [.network])

        let link = #"{"id": "l", "entity_type": "commodity", "entity_id": "item-9"}"#
        let sum = String(repeating: "0", count: 64)
        bench.answer(
            .files(
                Reply.row("used", links: link), Reply.row("other", sum: sum),
                Reply.row("old", at: Date(timeIntervalSinceNow: -3600)), Reply.row("arrived")
            ),
            .json("{}")
        )
        let second = bench.open()
        await second.retryAll()

        #expect(bench.paths(from: 1) == ["files", "arrived/links"])
        let search = try bench.server.sent(1).target
        #expect(search.contains("page=1") && search.contains("limit=100"))
        #expect(await second.uploads.isEmpty)
    }

    /// Many files can have arrived since the answer was lost.
    @Test
    func theSearchGoesOnUntilTheFilesAreOlderThanTheUpload() async throws {
        let bench = try await UploadBench(.hangUp)
        let queue = bench.open()
        _ = await queue.send(try bench.photo())
        let sum = String(repeating: "0", count: 64)
        let old = Date(timeIntervalSinceNow: -3600)

        bench.answer(
            .files(Reply.row("1", sum: sum), total: 900), .files(Reply.row("2", sum: sum), total: 900),
            .files(Reply.row("3", sum: sum, at: old), total: 900), .uploaded("file-1"), .json("{}")
        )
        await queue.retryAll()

        #expect(bench.paths(from: 1) == ["files", "files", "files", "uploads/file", "file-1/links"])
        #expect(try bench.server.sent(3).target.contains("page=3"))
    }

    @Test
    func anUploadDoesNotTakeTheFileOfAnotherOne() async throws {
        // The first file arrives and cannot be attached. The answer about the second one is lost.
        let bench = try await UploadBench(.uploaded(), .status(500), .hangUp)
        let queue = bench.open()
        _ = await queue.send(try bench.photo())
        _ = await queue.send(try bench.photo(), to: .to("item-2"))
        #expect(await queue.failures == [.server, .network])

        bench.answer(.files(Reply.row("file-1")), .uploaded("file-2"), .json("{}"))
        let second = await queue.uploads[1].id
        await queue.retry([second])
        await queue.settled()

        #expect(bench.paths(from: 3) == ["files", "uploads/file", "file-2/links"])
        #expect(await queue.uploads.map(\.target) == [.item])
    }

    @Test
    func aFileThatNeverLeftIsSentWithoutASearch() async throws {
        let bench = try await UploadBench()
        // Keep a listener for the next launch. Another parallel test can claim the first
        // listener's ephemeral port as soon as it stops. Both fixtures model the same owner.
        let back = try await StubServer { _ in .uploaded() }
        await bench.server.stop()
        let queue = bench.open()
        _ = await queue.send(try bench.photo())
        #expect(await queue.failures == [.network])
        #expect(await queue.records.map(\.tried) == [nil])

        let next = UploadQueue(try await .sample(back), folders: bench.folder.accounts, clock: TestClock())
        await next.retryAll()

        #expect(back.targets.first == "POST /api/v1/g/home/uploads/file")
        #expect(await next.uploads.isEmpty)
        #expect(try bench.stored.isEmpty)
    }

    @Test
    func aPhotoOfADocumentGoesToTheDocuments() async throws {
        let bench = try await UploadBench(.uploaded(), .json("{}"), .uploaded(), .json("{}"), .json("{}"))
        let queue = bench.open()

        _ = await queue.send(try bench.photo(isDocument: true))
        #expect(try attributes(of: bench.server.sent(1)) == [
            "entity_type": "commodity", "entity_id": "item-1", "meta": "documents"
        ])

        // A place has one set of files, so the file itself says that it is a document.
        _ = await queue.send(try bench.photo(isDocument: true), to: .to("area-1", .area))
        #expect(try attributes(of: bench.server.sent(3)) == [
            "entity_type": "area", "entity_id": "area-1", "meta": "files"
        ])
        let filed = try bench.server.sent(4)
        #expect(filed.method == "PUT")
        #expect(filed.target.hasSuffix("/g/home/files/file-1"))
        // The person can have named the file in the meantime.
        #expect(try attributes(of: filed) == ["category": "documents"])
        #expect(await queue.uploads.isEmpty)
    }

    @Test(arguments: [UploadTarget.item, .to("location-1", .location)])
    func aPhotoGoesToThePictures(target: UploadTarget) async throws {
        let bench = try await UploadBench(.uploaded(), .json("{}"))

        _ = await bench.open().send(try bench.photo(), to: target)

        #expect(bench.server.requests.count == 2)
        #expect(try attributes(of: bench.server.sent(1))["meta"] == "images")
    }

    @Test
    func aServerThatCannotChangeTheCategoryStillTakesTheFile() async throws {
        let bench = try await UploadBench(.uploaded(), .json("{}"), .status(422))
        let queue = bench.open()

        _ = await queue.send(try bench.photo(isDocument: true), to: .to("area-1", .area))

        #expect(await queue.uploads.isEmpty)
        #expect(bench.server.requests.count == 3)
    }

    @Test
    func aFileForTheInventoryIsAttachedToNothing() async throws {
        let bench = try await UploadBench(.uploaded())
        let queue = bench.open()

        _ = await queue.send(try bench.photo(), to: UploadTarget(owner: UploadBench.owner, inventory: "home"))

        #expect(await queue.uploads.isEmpty)
        #expect(bench.paths() == ["uploads/file"])
        let form = "name=\"file\"; filename=\"Bike.jpg\"\r\nContent-Type: image/jpeg\r\n\r\npicture\r\n"
        #expect(try bench.server.sent(0).text.contains(form))
    }

    @Test
    func aRestartKeepsWhereAFileGoes() async throws {
        let bench = try await UploadBench(.status(500))
        let place = UploadTarget.to("location-1", .location)
        _ = await bench.open().send(try bench.photo(isDocument: true), to: place)

        let queue = bench.open()

        #expect(await queue.uploads.map(\.target) == [place])
        #expect(await queue.records.map(\.isDocument) == [true])
    }

    @Test
    func oneBadFileDoesNotStopTheOthers() async throws {
        let bench = try await UploadBench(
            .status(413), .uploaded("file-2"), .json("{}"), .uploaded("file-3"), .json("{}")
        )
        let queue = bench.open()

        _ = await queue.send(try bench.photo("1"), try bench.photo("2"), try bench.photo("3"))

        #expect(await queue.failures == [.tooLarge])
        let bodies = bench.server.requests.filter { $0.target.hasSuffix("/uploads/file") }.map(\.text)
        #expect(zip(bodies, ["1", "2", "3"]).allSatisfy { $0.contains("\r\n\r\n\($1)\r\n") }, "The order has changed")
        await queue.discard(Set(await queue.uploads.map(\.id)))
        #expect(try bench.stored.isEmpty)
    }

    /// The screens of a place load again once, when the last of its files is there.
    @Test
    func theLastFileOfAPlaceIsTold() async throws {
        let bench = try await UploadBench(.uploaded("1"), .json("{}"), .uploaded("2"), .json("{}"), .status(413))
        let queue = bench.open()
        let last = Watched(UploadQueue.State())
        let states = await queue.updates()
        let listener = Task { for await state in states { last.change { $0 = state } } }
        defer { listener.cancel() }

        _ = await queue.send(try bench.photo("1"), try bench.photo("2"), try bench.photo("3"))

        let state = try await last.first { $0.uploads.first?.failure == .tooLarge }
        #expect(state.uploads.count == 1)
        #expect(state.arrivals == [.item: 1])
    }

    private func attributes(of request: StubServer.Request) throws -> [String: String] {
        let fields = try JSONValue(json: request.body)["data"]["attributes"].object
        return fields.names.reduce(into: [:]) { $0[$1] = fields[$1]?.text }
    }
}
