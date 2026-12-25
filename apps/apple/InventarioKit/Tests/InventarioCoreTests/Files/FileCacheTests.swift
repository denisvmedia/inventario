import CoreGraphics
import Foundation
import Testing

@testable import InventarioCore

@Suite(.timeLimit(.minutes(5)))
struct FileCacheTests {
    private let folder: Folder

    init() throws { folder = try Folder() }

    // MARK: Small pictures

    @Test
    func aPictureIsLoadedOnceForMemoryAndDisk() async throws {
        let server = try await StubServer { _ in .picture() }
        let cache = try FileCache.sample(server, in: folder.url)
        #expect(cache.cached("photo", .row) == nil)

        let picture = try await cache.picture(of: .sample(), .row)

        #expect(cache.cached("photo", .row) === picture)
        #expect(try await cache.picture(of: .sample(), .row) === picture)
        #expect(try folder.names == ["photo-row"])
        // The app was started again.
        #expect(try await FileCache.sample(server, in: folder.url).picture(of: .sample(), .row) != nil)
        cache.forgetPictures()
        #expect(cache.cached("photo", .row) == nil)
        #expect(try await cache.picture(of: .sample(), .row) != nil)
        #expect(server.targets == ["GET \(Links.thumbnail("photo", "small"))"])
    }

    @Test
    func eachSizeHasALinkOfItsOwn() async throws {
        let server = try await StubServer { _ in .picture() }
        let cache = try FileCache.sample(server, in: folder.url)

        for size in CoverSize.allCases { _ = try await cache.picture(of: .sample(), size) }

        #expect(server.targets.map { $0.split(separator: "/").last } == [
            "small?sig=fresh", "medium?sig=fresh", "large?sig=fresh"
        ])
        #expect(try folder.names == ["photo-detail", "photo-row", "photo-tile"])
    }

    @Test
    func thePlaceholderIsAskedForAgainAndNeverStored() async throws {
        let server = try await StubServer { _ in .placeholder }
        let clock = TestClock()
        let cache = try FileCache.sample(server, in: folder.url, clock: clock)
        let loading = Task { try await cache.picture(of: .sample(), .row) }

        for (count, pause) in [(1, 600), (2, 1600), (3, 3500)] {
            try await clock.hasSleeper(for: .milliseconds(pause))
            #expect(server.requests.count == count)
            // Others can load while this one waits: all four places are free.
            for _ in 1...4 { #expect(await cache.downloads.enterNow()) }
            for _ in 1...4 { await cache.downloads.leave() }
            clock.advance(by: .milliseconds(pause))
        }

        #expect(try await loading.limitedValue == nil)
        #expect(server.requests.count == 4)
        #expect(try folder.names.isEmpty)
    }

    @Test
    func theNextRequestTakesTheRenewedLink() async throws {
        let server = try await StubServer { [answers = Watched(0)] request in
            if request.target.hasSuffix("sig=expired") { return .status(401) }
            guard request.target.contains("/files/download/") else { return .json(Links.answer("photo")) }
            return answers.change { $0 += 1; return $0 } < 2 ? .placeholder : .picture()
        }
        let clock = TestClock()
        let cache = try FileCache.sample(server, in: folder.url, clock: clock)
        let loading = Task { try await cache.picture(of: .sample(signature: "expired"), .row) }

        try await clock.hasSleeper(for: .milliseconds(600))
        clock.advance(by: .milliseconds(600))

        #expect(try await loading.limitedValue != nil)
        #expect(server.targets == [
            "GET \(Links.thumbnail("photo", signature: "expired"))", "GET /api/v1/g/home/files/photo",
            "GET \(Links.thumbnail("photo"))", "GET \(Links.thumbnail("photo"))"
        ])
    }

    @Test
    func aPictureAppearsWhenTheServerHasMadeIt() async throws {
        let server = try await StubServer { [requests = Watched(0)] _ in
            requests.change { $0 += 1; return $0 } < 3 ? .placeholder : .picture()
        }
        let clock = TestClock()
        let cache = try FileCache.sample(server, in: folder.url, clock: clock)
        let loading = Task { try await cache.picture(of: .sample(), .row) }

        for pause in [600, 1600] {
            try await clock.hasSleeper(for: .milliseconds(pause))
            clock.advance(by: .milliseconds(pause))
        }

        #expect(try await loading.limitedValue != nil)
        #expect(try folder.names == ["photo-row"])
    }

    @Test
    func aPictureThatIsMissingIsNoFailure() async throws {
        let server = try await StubServer { request in
            request.target.contains("/g/home/") ? .json(#"{"meta": {"signed_urls": {}}}"#) : .status(404)
        }
        let cache = try FileCache.sample(server, in: folder.url)

        #expect(try await cache.picture(of: .sample(), .row) == nil)
        #expect(server.requests.count == 1)
        #expect(try await cache.picture(of: ItemCover(fileID: "photo", thumbnails: nil), .row) == nil)
        #expect(server.requests.count == 2)
    }

    @Test
    func aThumbnailOfSevenMegabytesIsRefused() async throws {
        let server = try await StubServer { _ in .picture(Picture.jpeg() + Data(count: 7 << 20)) }
        let cache = try FileCache.sample(server, in: folder.url)

        await #expect(throws: Failure.tooLarge) { try await cache.picture(of: .sample(), .row) }

        #expect(try folder.names.isEmpty)
    }

    @Test
    func aStoredFileThatIsNoPictureIsReplaced() async throws {
        let server = try await StubServer { _ in .picture() }
        let clock = TestClock()
        let cache = try FileCache.sample(server, in: folder.url, clock: clock)
        try Data("no picture".utf8).write(to: folder.file("photo-row"))

        let loading = Task { try await cache.picture(of: .sample(), .row) }
        try await clock.hasSleeper(for: .milliseconds(600))
        #expect(try folder.names.isEmpty)
        clock.advance(by: .milliseconds(600))

        #expect(try await loading.limitedValue != nil)
        #expect(server.requests.count == 1)
    }

    // MARK: Originals

    @Test(arguments: [Reply.status(404), .whole(200, Data(), headers: ["Content-Type: text/plain"])])
    func anOriginalThatIsMissingOrEmptyIsAFailure(reply: Reply) async throws {
        let server = try await StubServer { _ in reply }
        let cache = try FileCache.sample(server, in: folder.url)

        await #expect(throws: Failure.missing) { try await cache.original(of: .sample()) }

        #expect(try folder.names.isEmpty)
    }

    @Test
    func aDownloadThatBreaksOffLeavesNothing() async throws {
        let server = try await StubServer { _ in
            let head = "HTTP/1.1 200 OK\r\nContent-Type: image/jpeg\r\nContent-Length: 100\r\n\r\nhalf"
            return Reply(parts: [.bytes(Data(head.utf8)), .end])
        }
        let cache = try FileCache.sample(server, in: folder.url)

        await #expect(throws: Failure.network) { try await cache.original(of: .sample()) }
        await #expect(throws: Failure.network) { try await cache.picture(of: .sample(), .row) }

        #expect(try folder.names.isEmpty)
    }

    /// Without a length, the system takes what has arrived for everything.
    @Test
    func anAnswerWithoutALengthThatIsCutOffIsNotStored() async throws {
        let isCutOff = Watched(true)
        let server = try await StubServer { _ in .parts(isCutOff: isCutOff.value) }
        let cache = try FileCache.sample(server, in: folder.url)
        let file = try InventarioCore.Attachment.sample(size: Picture.jpeg().count)

        await #expect(throws: Failure.network) { try await cache.picture(of: .sample(), .row) }
        await #expect(throws: Failure.network) { try await cache.original(of: file) }
        #expect(try folder.names.isEmpty)

        isCutOff.change { $0 = false }
        #expect(try await cache.picture(of: .sample(), .row) != nil)
        #expect(try Data(contentsOf: await cache.original(of: file)) == Picture.jpeg())
        // The system would not notice the missing end of a compressed file either.
        #expect(server.requests.allSatisfy { $0["Accept-Encoding"] == "identity" })
    }

    /// The server says 0 for a file whose size it does not know.
    @Test
    func anOriginalOfUnknownSizeIsStored() async throws {
        let server = try await StubServer { _ in .parts() }
        let file = try InventarioCore.Attachment.sample(size: 0)

        #expect(file.size == nil)
        _ = try await FileCache.sample(server, in: folder.url).original(of: file)

        #expect(try folder.names == ["photo-original"])
    }

    /// The assertion in `PictureFile.decode` stops the test when a call from the main actor decodes there.
    @Test @MainActor
    func theMainThreadDecodesNothing() async throws {
        let server = try await StubServer { _ in .picture(Picture.jpeg(width: 800, height: 600)) }
        let cache = try FileCache.sample(server, in: folder.url)

        let small = try #require(try await cache.picture(of: .sample(), .tile))
        let large = try await cache.picture(ofOriginal: .sample(), longerSide: 400)

        #expect(small.width == 360 && small.height == 270)
        #expect(large.width == 400 && large.height == 300)
        await cache.trim()
    }

    /// The files have a size and no content, so they take no room on the disk.
    @Test
    func theFolderKeepsThreeHundredMegabytes() async throws {
        let cache = try await FileCache.sample(StubServer(), in: folder.url)
        for (number, bytes) in [200 << 20, 200 << 20, 100 << 20, 1].enumerated() {
            let file = folder.file("\(number)")
            try Data().write(to: file)
            let handle = try FileHandle(forWritingTo: file)
            try handle.truncate(atOffset: UInt64(bytes))
            try handle.close()
            let lastUse = Date(timeIntervalSinceNow: -100 * TimeInterval(number + 1))
            try FileManager.default.setAttributes([.modificationDate: lastUse], ofItemAtPath: file.path)
        }

        await cache.trim()

        #expect(try folder.names == ["0", "2"])
    }

    @Test
    func onePhotoIsDecodedAtATime() async throws {
        let server = try await StubServer { _ in .picture() }
        let cache = try FileCache.sample(server, in: folder.url)
        #expect(await cache.decoding.enterNow())
        let photos = (1...2).map { _ in
            Task { try await cache.picture(ofOriginal: .sample(), longerSide: 400) }
        }
        try await cache.decoding.hasLine(longerThan: 1)

        photos[0].cancel()
        await #expect(throws: CancellationError.self) { try await photos[0].limitedValue }
        await cache.decoding.leave()

        #expect(try await photos[1].limitedValue.width == 40)
        #expect(await cache.decoding.enterNow())
    }

    @Test
    func anOriginalThatIsNoPictureStaysAsAFile() async throws {
        let server = try await StubServer { _ in .json("text") }
        let cache = try FileCache.sample(server, in: folder.url)

        await #expect(throws: Failure.unexpected) {
            try await cache.picture(ofOriginal: .sample(type: "text/plain"), longerSide: 400)
        }

        #expect(try folder.text("photo-original") == "text")
    }

    @Test
    func anOriginalIsLoadedUnaskedOnlyWhenItCostsNothingOrNothingElseIsThere() async throws {
        let server = try await StubServer { _ in .picture() }
        let row = try JSONValue(json: Data(#"{"id": "photo", "mime_type": "image/jpeg"}"#.utf8))
        let photo = try InventarioCore.Attachment(row, in: JSONValue(json: Data(Links.answer("photo").utf8)))
        let withoutThumbnail = try InventarioCore.Attachment.sample("scan", type: "image/heic")
        let limited = try FileCache.sample(server, in: folder.url, hasNoDataLimit: false)
        let unlimited = try FileCache.sample(server, in: folder.url, hasNoDataLimit: true)

        #expect(await unlimited.loadsUnasked(photo))
        #expect(await limited.loadsUnasked(withoutThumbnail))
        #expect(await !limited.loadsUnasked(photo))
        _ = try await limited.original(of: photo)
        #expect(await limited.loadsUnasked(photo))
    }

    /// It has no limit on the Mac that builds this, or it has one. It only has to answer.
    @Test
    func theSystemSaysWhetherTheNetworkHasALimit() async throws {
        _ = try await Task { await NetworkLimit.isAbsent() }.limitedValue
    }
}
