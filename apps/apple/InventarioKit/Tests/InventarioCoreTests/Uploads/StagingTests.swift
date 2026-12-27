import Foundation
import Testing

@testable import InventarioCore

/// How a file of another app becomes one of the queue.
@Suite(.timeLimit(.minutes(5)))
struct StagingTests {
    private let names = FileName.Defaults(photo: "Photo", document: "Document")

    private func document(_ name: String, _ content: String, in bench: UploadBench) throws -> URL {
        try Data(content.utf8).write(to: bench.folder.file(name))
        return bench.folder.file(name)
    }

    @Test
    func aPickedDocumentIsCopiedAndSent() async throws {
        let bench = try await UploadBench(.uploaded(), .json("{}"))
        let queue = bench.open()
        let source = try document("Manual.pdf", "pages", in: bench)

        let failures = await queue.take([.document(at: source)], to: .item, names: names)
        await queue.settled()

        #expect(failures.isEmpty)
        #expect(try String(contentsOf: source, encoding: .utf8) == "pages", "The original stays")
        let request = try bench.server.sent(0)
        #expect(request.text.contains("filename=\"Manual.pdf\"\r\nContent-Type: application/pdf\r\n\r\npages\r\n"))
        #expect(try bench.server.sent(1).text.contains(#""meta":"documents""#))
    }

    /// An image that somebody chooses as a document is one.
    @Test
    func theWayOfAFileDecidesWhatItIs() async throws {
        let bench = try await UploadBench()
        await bench.server.stop()
        let queue = bench.open()
        let photo = PickedFile(isPhoto: true) { target in
            try Data("p".utf8).write(to: target)
            return .init(name: "1000012345.heic", mimeType: "image/heic")
        }

        _ = await queue.take(
            [.document(at: try document("Receipt.png", "r", in: bench)), photo], to: .item, names: names
        )
        await queue.settled()

        #expect(await queue.records.map(\.title) == ["Receipt.png", "Photo.heic"])
        #expect(await queue.records.map(\.mimeType) == ["image/png", "image/heic"])
        #expect(await queue.records.map(\.isDocument) == [true, false])
    }

    @Test
    func aFileThatCannotBeReadIsToldAndForgotten() async throws {
        let bench = try await UploadBench()
        let queue = bench.open()
        let folder = bench.folder.file("Notes.pages")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let cloud = PickedFile(isPhoto: true) { target in
            try Data("half".utf8).write(to: target)
            let reason = URLError(.notConnectedToInternet)
            throw NSError(domain: "Photos", code: 1, userInfo: [NSUnderlyingErrorKey: reason])
        }

        let failures = await queue.take(
            [
                .document(at: bench.folder.file("missing.pdf")), .document(at: folder),
                .document(at: try document("empty.txt", "", in: bench)), cloud
            ],
            to: .item, names: names
        )

        #expect(failures == [.storage, .storage, .invalidFields, .network])
        #expect(await queue.uploads.isEmpty)
        #expect(try bench.stored.isEmpty)
    }

    /// The person sees the file at once, also when it takes a while to get it.
    @Test
    func aFileIsInTheQueueWhileItIsCopied() async throws {
        let bench = try await UploadBench(.uploaded("2"), .json("{}"))
        let queue = bench.open()
        let (begun, held) = (Watched(false), Latch())
        let slow = PickedFile(isPhoto: true) { target in
            begun.change { $0 = true }
            await held.wait()
            try Data("slow".utf8).write(to: target)
            return .init(name: "slow.jpg", mimeType: "image/jpeg")
        }

        let taking = Task { await queue.take([slow], to: .item, names: names) }
        try await begun.first { $0 }
        #expect(await queue.uploads.map(\.failure) == [nil])
        // Neither of these can do anything with it yet.
        await queue.retryAll()
        await queue.resumeAll()
        #expect(bench.server.requests.isEmpty)

        await queue.discard(Set(await queue.uploads.map(\.id)))
        held.open()

        #expect(try await taking.limitedValue.isEmpty, "Nobody waits for it any more")
        #expect(try bench.stored.isEmpty)
        #expect(bench.server.requests.isEmpty)
    }

    /// The names of the files are in the order in which they were picked, whatever the disk says about their age.
    @Test
    func aRestartKeepsTheOrder() async throws {
        let bench = try await UploadBench()
        await bench.server.stop()
        for text in ["1", "2", "3"] { _ = await bench.open().send(try bench.photo(text)) }

        let queue = bench.open()

        let records = await queue.uploads.map(\.id)
        let contents = await queue.records.map { try? String(contentsOf: queue.store.asset(of: $0), encoding: .utf8) }
        #expect(records.count == 3)
        #expect(contents == ["1", "2", "3"])
    }

    @Test
    func aFileThatIsDiscardedOnItsWayStops() async throws {
        let bench = try await UploadBench(.silence)
        let queue = bench.open()
        _ = await queue.add([try bench.photo()], to: .item)
        try await bench.server.request(0)

        await queue.discard(Set(await queue.uploads.map(\.id)))
        let wait = await ContinuousClock().measure { await queue.settled() }
        #expect(wait < .seconds(20), "The request goes on until nobody answers")

        #expect(bench.server.requests.count == 1)
        #expect(try bench.stored.isEmpty)
        #expect(await queue.uploads.isEmpty)
    }

    /// Somebody has deleted the file on the server before it was attached.
    @Test
    func aFileThatTheServerHasLostIsSentAgain() async throws {
        let bench = try await UploadBench(.uploaded("1"), .status(404))
        let queue = bench.open()
        _ = await queue.send(try bench.photo())
        #expect(await queue.failures == [.missing])

        bench.answer(.files(), .uploaded("2"), .json("{}"))
        await queue.retryAll()

        #expect(bench.paths(from: 2) == ["files", "uploads/file", "2/links"])
    }

    /// The server says 422 when the item is gone. The file is still there, so it is not sent again.
    @Test
    func anItemThatIsGoneIsMissing() async throws {
        let bench = try await UploadBench(.uploaded("1"), .status(422))
        let queue = bench.open()
        _ = await queue.send(try bench.photo())
        #expect(await queue.failures == [.missing])

        bench.answer(.status(422))
        await queue.retryAll()

        #expect(bench.paths(from: 2) == ["1/links"])
    }

    /// The library calls a photo without a name by a UUID.
    @Test(arguments: [
        ("IMG_0042.HEIC", "IMG_0042.HEIC", "image/heic"), ("\(UUID().uuidString).jpeg", "Photo.jpeg", "image/jpeg")
    ])
    func aPhotoOfTheLibraryLeavesNoTemporaryFile(name: String, title: String, type: String) async throws {
        let folder = try Folder()
        let (fetched, target) = (folder.file("fetched"), folder.file("target"))
        try Data("photo".utf8).write(to: fetched)

        let staged = try await PickedFile.photo { (fetched, name) }.stage(at: target, names)

        #expect(staged.title == title)
        #expect(staged.mimeType == type)
        #expect(!staged.isDocument)
        #expect(try String(contentsOf: target, encoding: .utf8) == "photo")
        #expect(!FileManager.default.fileExists(atPath: fetched.path(percentEncoded: false)))
    }

    @Test
    func aPhotoThatCannotBeKeptLeavesNoTemporaryFile() async throws {
        let folder = try Folder()
        let fetched = folder.file("fetched")
        try Data("photo".utf8).write(to: fetched)

        await #expect(throws: Failure.storage) {
            try await PickedFile.photo { (fetched, "a.jpg") }.stage(at: folder.file("missing/target"), names)
        }
        #expect(!FileManager.default.fileExists(atPath: fetched.path(percentEncoded: false)))
    }
}
