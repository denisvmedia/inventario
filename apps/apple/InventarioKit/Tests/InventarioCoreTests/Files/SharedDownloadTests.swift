import CoreGraphics
import Foundation
import Testing

@testable import InventarioCore

/// Many views ask for pictures at once, and leave the screen again.
@Suite(.timeLimit(.minutes(5)))
struct SharedDownloadTests {
    private let folder: Folder

    init() throws { folder = try Folder() }

    /// Answers downloads when `held` is open.
    private func holding(_ held: Latch) async throws -> StubServer {
        try await StubServer { _ in
            await held.wait()
            return .picture()
        }
    }

    private func load(_ names: [String], from cache: FileCache) -> [Task<CGImage?, any Error>] {
        names.map { name in Task { try await cache.picture(of: .sample(name), .row) } }
    }

    @Test
    func atMostFourDownloadsRunAtOnce() async throws {
        let held = Latch()
        let server = try await holding(held)
        let cache = try FileCache.sample(server, in: folder.url)

        let rows = load((1...12).map { "photo-\($0)" }, from: cache)
        try await cache.downloads.hasLine(longerThan: 7)
        try await server.request(3)
        #expect(server.requests.count == 4)
        held.open()

        for row in rows { #expect(try await row.limitedValue != nil) }
        #expect(server.requests.count == 12)
    }

    @Test
    func largeFilesLeaveAPlaceForPictures() async throws {
        let held = Latch()
        let server = try await StubServer { request in
            if request.target.contains("/download/files/") { await held.wait() }
            return .picture()
        }
        let cache = try FileCache.sample(server, in: folder.url)
        let files = (1...4).map { number in
            Task { try await cache.original(of: .sample("file-\(number)")) }
        }
        try await cache.largeDownloads.hasLine(longerThan: 0)

        for row in load(["photo-1", "photo-2"], from: cache) { #expect(try await row.limitedValue != nil) }

        held.open()
        for file in files { _ = try await file.limitedValue }
    }

    @Test
    func manyViewsWaitForOneDownload() async throws {
        let held = Latch()
        let server = try await holding(held)
        let cache = try FileCache.sample(server, in: folder.url)

        let rows = load(Array(repeating: "photo", count: 20), from: cache)
        try await cache.thumbnails.has(20, for: .init(file: .init(fileID: "photo", size: .row), signIn: 0))
        held.open()

        for row in rows { #expect(try await row.limitedValue != nil) }
        #expect(server.requests.count == 1)
    }

    @Test
    func manyViewsWaitForOneOriginal() async throws {
        let held = Latch()
        let server = try await holding(held)
        let cache = try FileCache.sample(server, in: folder.url)

        let pages = (1...5).map { _ in Task { try await cache.original(of: .sample()) } }
        try await cache.originals.has(5, for: .init(file: "photo-original", signIn: 0))
        held.open()

        for page in pages { #expect(try await page.limitedValue == folder.file("photo-original")) }
        _ = try await cache.original(of: .sample())
        #expect(server.requests.count == 1)
    }

    @Test
    func aRowThatLeavesTheScreenTakesNothingFromAnother() async throws {
        let held = Latch()
        let server = try await holding(held)
        let cache = try FileCache.sample(server, in: folder.url)
        let rows = load(["photo", "photo"], from: cache)
        try await cache.thumbnails.has(2, for: .init(file: .init(fileID: "photo", size: .row), signIn: 0))

        // The first row can be the one that started the download.
        rows[0].cancel()

        await #expect(throws: CancellationError.self) { try await rows[0].limitedValue }
        held.open()
        #expect(try await rows[1].limitedValue != nil)
        #expect(server.requests.count == 1)
    }

    @Test
    func aDownloadThatNobodyWaitsForEndsAndLeavesNothing() async throws {
        let (count, held) = (Watched(0), Latch())
        let server = try await StubServer { _ in
            guard count.change({ $0 += 1; return $0 }) == 1 else { return .picture() }
            return .slow("half", then: "rest", after: held, type: "image/jpeg")
        }
        defer { held.open() }
        let cache = try FileCache.sample(server, in: folder.url)
        let row = load(["photo"], from: cache)[0]
        try await server.request(0)

        row.cancel()
        await #expect(throws: CancellationError.self) { try await row.limitedValue }

        // The row is on the screen again, and it does not wait for the old answer.
        #expect(try await load(["photo"], from: cache)[0].limitedValue != nil)
        #expect(server.requests.count == 2)
        try await folder.has(["photo-row"])
    }

    @Test
    func rowsThatAreScrolledPastAskForNothing() async throws {
        let held = Latch()
        let server = try await holding(held)
        let cache = try FileCache.sample(server, in: folder.url)
        let shown = load((1...4).map { "photo-\($0)" }, from: cache)
        try await server.request(3)
        let passed = load((5...200).map { "photo-\($0)" }, from: cache)
        try await cache.downloads.hasLine(longerThan: 195)

        passed.forEach { $0.cancel() }
        for row in passed { await #expect(throws: CancellationError.self) { try await row.limitedValue } }
        try await cache.downloads.hasNoLine()
        held.open()

        for row in shown { _ = try await row.limitedValue }
        #expect(server.requests.count == 4)
        // All four places are free again.
        for row in load((201...208).map { "photo-\($0)" }, from: cache) { _ = try await row.limitedValue }
    }

    @Test
    func aFailureReachesAllWhoWait() async throws {
        let held = Latch()
        let server = try await StubServer { _ in
            await held.wait()
            return .status(500)
        }
        let cache = try FileCache.sample(server, in: folder.url)
        let rows = load(["photo", "photo", "photo"], from: cache)
        try await cache.thumbnails.has(3, for: .init(file: .init(fileID: "photo", size: .row), signIn: 0))
        held.open()

        for row in rows { await #expect(throws: Failure.server) { try await row.limitedValue } }
        #expect(server.requests.count == 1)
    }

    @Test
    func theEndOfTheConnectionEndsADownload() async throws {
        let held = Latch()
        defer { held.open() }
        let server = try await holding(held)
        let connection = try Connection.sample(server)
        let cache = FileCache(in: folder.url, for: "home", from: connection)
        let rows = load(["photo", "photo"], from: cache)
        try await server.request(0)

        await connection.close()

        for row in rows { await #expect(throws: CancellationError.self) { try await row.limitedValue } }
        #expect(try folder.names.isEmpty)
    }
}

extension SharedWork {
    /// Waits until this many wait for the work.
    func has(_ count: Int, for key: Key) async throws {
        while callers(for: key) != count {
            try Task.checkCancellation()
            await Task.yield()
        }
    }
}

extension Gate {
    func hasNoLine() async throws {
        while line > 0 {
            try Task.checkCancellation()
            await Task.yield()
        }
    }
}

extension Folder {
    /// Waits until the folder has these files and no others. A download that was canceled takes a moment to clean up.
    func has(_ expected: [String]) async throws {
        while try names != expected {
            try Task.checkCancellation()
            try await Task.sleep(for: .milliseconds(5))
        }
    }
}
