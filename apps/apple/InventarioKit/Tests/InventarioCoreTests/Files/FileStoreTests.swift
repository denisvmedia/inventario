import Foundation
import Testing

@testable import InventarioCore

struct FileStoreTests {
    private let folder: Folder
    private let store: FileStore

    init() throws {
        folder = try Folder()
        store = FileStore(folder: folder.url)
    }

    private func add(_ name: String, bytes: Int = 100, usedBefore seconds: TimeInterval) throws {
        try Data(count: bytes).write(to: folder.file(name))
        try FileManager.default.setAttributes(
            [.modificationDate: Date(timeIntervalSinceNow: -seconds)],
            ofItemAtPath: folder.file(name).path(percentEncoded: false)
        )
    }

    @Test
    func theFilesThatWereUsedLongestAgoGoFirst() throws {
        try add("a", usedBefore: 400)
        try add("b", usedBefore: 300)
        try add("c", usedBefore: 200)
        try add("d", usedBefore: 100)
        store.touch("a")

        #expect(!store.trim(to: 400))
        #expect(try folder.names == ["a", "b", "c", "d"])
        #expect(store.trim(to: 250))

        #expect(try folder.names == ["a", "d"])
    }

    /// A picture that is read from the disk is in use, as much as an original.
    @Test
    func readingAFileKeepsIt() async throws {
        let server = try await StubServer { _ in .picture() }
        let cache = try FileCache.sample(server, in: folder.url)
        _ = try await cache.picture(of: .sample("a"), .row)
        _ = try await cache.original(of: .sample("a"))
        for name in ["a-row", "a-original"] { try add(name, usedBefore: 400) }
        try Picture.jpeg().write(to: folder.file("a-row"))
        try add("b", usedBefore: 200)
        cache.forgetPictures()

        _ = try await cache.picture(of: .sample("a"), .row)
        _ = try await cache.original(of: .sample("a"))
        store.trim(to: Picture.jpeg().count + 100)

        #expect(try folder.names == ["a-original", "a-row"])
        #expect(server.requests.count == 2)
    }

    /// The app has ended in the middle of a download. Another one is under way.
    @Test
    func whatIsLeftOfADownloadGoesAndIsNeverRead() async throws {
        try add(".old.part", usedBefore: 7200)
        try add(".new.part", usedBefore: 10)
        let server = try await StubServer { _ in .picture() }

        _ = try await FileCache.sample(server, in: folder.url).original(of: .sample())
        store.trim(to: 10_000)

        #expect(try folder.names == [".new.part", "photo-original"])
        #expect(server.requests.count == 1)
    }

    @Test
    func aFullDiskCostsTheOlderHalf() async throws {
        for number in 1...4 { try add("\(number)", usedBefore: TimeInterval(number)) }
        let tries = Watched(0)

        let isStored = try await store.store("photo") { draft in
            guard tries.change({ $0 += 1; return $0 }) > 1 else { throw Failure.storage }
            try Data("content".utf8).write(to: draft)
            return true
        }

        #expect(isStored)
        #expect(try folder.names == ["1", "2", "photo"])
    }

    @Test
    func aDiskThatStaysFullIsAFailureAndLeavesNothing() async throws {
        let tries = Watched(0)

        await #expect(throws: Failure.storage) {
            try await store.store("photo") { draft in
                tries.change { $0 += 1 }
                try Data("half".utf8).write(to: draft)
                throw Failure.storage
            }
        }

        // There was nothing to delete, so there was nothing to gain.
        #expect(tries.value == 1)
        #expect(try folder.names.isEmpty)
    }

    /// The data of the account was deleted while a file arrived.
    @Test
    func aDownloadDoesNotBringTheFolderBack() async throws {
        await #expect(throws: Failure.storage) {
            try await store.store("photo") { [folder] draft in
                try Data("content".utf8).write(to: draft)
                try FileManager.default.removeItem(at: folder.url)
                return true
            }
        }

        #expect(!FileManager.default.fileExists(atPath: folder.url.path(percentEncoded: false)))
    }

    @Test
    func theFolderIsMadeWhenItIsNeededAndIsInNoBackup() async throws {
        let store = FileStore(folder: folder.file("scope-account/media"))
        #expect(!store.trim(to: 0))
        #expect(try folder.names.isEmpty)

        let isStored = try await store.store("photo") { draft in
            try Data("content".utf8).write(to: draft)
            return true
        }

        #expect(isStored && store.has("photo"))
        #expect(try store.folder.resourceValues(forKeys: [.isExcludedFromBackupKey]).isExcludedFromBackup == true)
    }
}
