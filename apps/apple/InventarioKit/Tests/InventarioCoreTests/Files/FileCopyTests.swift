import Foundation
import Testing

@testable import InventarioCore

/// Copies of complete files for other apps, and how much of a file has arrived.
@Suite(.timeLimit(.minutes(5)))
struct FileCopyTests {
    private let folder: Folder
    private let copies: Folder

    init() throws {
        folder = try Folder()
        copies = try Folder()
    }

    @Test
    func aCopyHasAReadableNameAndOutlivesTheCache() async throws {
        let server = try await StubServer { _ in .picture() }
        let cache = try FileCache.sample(server, in: folder.url)

        let first = try await cache.copy(of: .sample(), in: copies.url)
        let second = try await cache.copy(of: .sample(), in: copies.url)
        try FileManager.default.removeItem(at: folder.url)

        #expect(first.lastPathComponent == "Title.jpg")
        #expect(second.lastPathComponent == "Title.jpg")
        #expect(first != second)
        #expect(try Data(contentsOf: first) == Picture.jpeg())
        #expect(server.requests.count == 1)
    }

    /// The account can have signed out, and its folders with it.
    @Test
    func aCopyBringsNoFolderBack() async throws {
        let server = try await StubServer { _ in .picture() }
        let cache = try FileCache.sample(server, in: folder.url)
        let gone = copies.file("gone")

        await #expect(throws: Failure.storage) { try await cache.copy(of: .sample(), in: gone) }

        #expect(try copies.names.isEmpty)
    }

    @Test
    func aFailedDownloadLeavesNoCopy() async throws {
        let server = try await StubServer { _ in .status(500) }
        let cache = try FileCache.sample(server, in: folder.url)

        await #expect(throws: Failure.server) { try await cache.copy(of: .sample(), in: copies.url) }

        #expect(try copies.names.isEmpty)
        #expect(try cache.arrivedBytes(of: .sample()) == nil)
    }

    @Test
    func aDownloadTellsHowMuchHasArrived() async throws {
        let rest = Latch()
        let server = try await StubServer { _ in .slow("[1,2,", then: "3]", after: rest) }
        let cache = try FileCache.sample(server, in: folder.url)
        let file = try InventarioCore.Attachment.sample(type: "application/json", size: 7)
        #expect(cache.arrivedBytes(of: file) == nil)

        let loading = Task { try await cache.original(of: file) }
        while cache.arrivedBytes(of: file) != 5 { try await Task.sleep(for: .milliseconds(5)) }
        rest.open()

        _ = try await loading.value
        #expect(cache.arrivedBytes(of: file) == nil)
    }
}
