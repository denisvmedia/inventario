import Foundation
import Testing

@testable import InventarioCore

/// The app can end between any two steps, and the disk can be full at any of them.
@Suite(.timeLimit(.minutes(5)))
struct UploadRestartTests {
    private let id = UUID()

    /// Puts files on the disk as an app has left them. `parts` are the ends of their names.
    private func leave(
        _ parts: String..., sent: String? = nil, tried: Date? = nil, number: Int = 1, in bench: UploadBench
    ) throws {
        let folder = try bench.folder.accounts.folder("uploads", of: UploadBench.owner, in: .lasting)
        let record = UploadRecord(
            id: id, number: number, target: .item, title: "Bike.jpg", mimeType: "image/jpeg", isDocument: false,
            sent: sent, tried: tried
        )
        for part in parts {
            let content = part == "json" ? try JSONEncoder().encode(record) : Data(UploadBench.picture.utf8)
            try content.write(to: folder.appending(path: "\(id.uuidString).\(part)"))
        }
    }

    @Test
    func aCopyThatDidNotEndIsNoUpload() async throws {
        let bench = try await UploadBench()
        try leave("part", in: bench)
        let folder = try bench.folder.accounts.folder("uploads", of: UploadBench.owner, in: .lasting)
        try Data("{".utf8).write(to: folder.appending(path: ".dat.nosync1234"))

        await bench.open().resumeAll()

        #expect(try bench.stored.isEmpty)
        #expect(bench.server.requests.isEmpty)
    }

    @Test
    func aCompleteCopyWithARecordIsSent() async throws {
        let bench = try await UploadBench(.uploaded(), .json("{}"))
        try leave("part", "json", in: bench)
        let queue = bench.open()
        #expect(await queue.uploads.map(\.id) == [id])

        await queue.resumeAll()

        #expect(bench.paths() == ["uploads/file", "file-1/links"])
        #expect(try bench.server.sent(0).text.contains("\r\n\r\npicture\r\n"))
        #expect(try bench.stored.isEmpty)
    }

    @Test(arguments: ["asset", "json"])
    func aHalfOfAnUploadIsRemoved(part: String) async throws {
        let bench = try await UploadBench()
        try leave(part, in: bench)

        await bench.open().resumeAll()

        #expect(try bench.stored.isEmpty)
        #expect(bench.server.requests.isEmpty)
    }

    @Test
    func aFileThatWasTriedIsSearchedFirst() async throws {
        let bench = try await UploadBench(.files(Reply.row("arrived")), .json("{}"))
        try leave("asset", "json", tried: Date(), in: bench)

        await bench.open().resumeAll()

        #expect(bench.paths() == ["files", "arrived/links"])
    }

    @Test
    func aFileThatTheServerHasIsOnlyAttached() async throws {
        let bench = try await UploadBench(.json("{}"))
        try leave("asset", "json", sent: "file-1", tried: Date(), in: bench)

        await bench.open().resumeAll()

        #expect(bench.paths() == ["file-1/links"])
        #expect(try bench.stored.isEmpty)
    }

    /// Whatever the server sees, the disk already has what the next start needs to know about it.
    @Test
    func theDiskKnowsEachStepBeforeTheServer() async throws {
        let folder = try Folder()
        let seen = Watched<[UploadRecord?]>([])
        let server = try await StubServer { request in
            seen.change { $0 += UploadStore(folders: folder.accounts).read(except: []).records }
            return request.target.hasSuffix("/uploads/file") ? .uploaded() : .json("{}")
        }
        let moment = Date(timeIntervalSince1970: 1_800_000_000.5)
        let queue = UploadQueue(
            try await .sample(server), folders: folder.accounts, clock: TestClock(), now: { moment }
        )
        try Data("picture".utf8).write(to: folder.file("photo"))

        _ = await queue.send(
            StagedFile(folder.file("photo"), title: "a", mimeType: "image/jpeg", isDocument: false)
        )

        #expect(seen.value.map { $0?.tried } == [moment, moment])
        #expect(seen.value.map { $0?.sent } == [nil, "file-1"])
    }

    /// A folder that takes no new files stands for a full disk.
    @Test
    func aFullDiskStopsAnUploadBeforeItLeaves() async throws {
        let bench = try await UploadBench(.uploaded(), .json("{}"))
        try leave("asset", "json", in: bench)
        let queue = bench.open()
        let folder = try bench.folder.accounts.folder("uploads", of: UploadBench.owner, in: .lasting)
        try allowWriting(false, in: folder)
        defer { try? allowWriting(true, in: folder) }

        await queue.resumeAll()

        // Nobody could tell after a restart that the server can have the file.
        #expect(bench.server.requests.isEmpty)
        #expect(await queue.failures == [.storage])

        try allowWriting(true, in: folder)
        await queue.retryAll()
        #expect(bench.paths().first?.isEmpty == false)
        #expect(await queue.uploads.isEmpty)
    }

    @Test
    func aFullDiskBeforeTheAttachmentLosesNothing() async throws {
        let bench = try await UploadBench()
        try leave("asset", "json", in: bench)
        let folder = try bench.folder.accounts.folder("uploads", of: UploadBench.owner, in: .lasting)
        let server = try await StubServer { request in
            guard request.target.hasSuffix("/uploads/file") else { return .json("{}") }
            try? FileManager.default.setAttributes([.posixPermissions: 0o500], ofItemAtPath: folder.path())
            return .uploaded()
        }
        defer { try? allowWriting(true, in: folder) }
        let queue = UploadQueue(try await .sample(server), folders: bench.folder.accounts, clock: TestClock())

        await queue.resumeAll()

        // An attached file could not be found again after a restart, and would be sent twice.
        #expect(server.requests.count == 1)
        #expect(await queue.failures == [.storage])

        try allowWriting(true, in: folder)
        await queue.retryAll()
        #expect(server.targets.last == "POST /api/v1/g/home/files/file-1/links")
        #expect(server.requests.count == 2)
    }

    /// Before the first unlock of the device nothing can be read, and nothing may be taken for a leftover.
    @Test
    func aRecordThatCannotBeReadNowIsReadLater() async throws {
        let bench = try await UploadBench(.uploaded(), .json("{}"))
        try leave("asset", "json", in: bench)
        let folder = try bench.folder.accounts.folder("uploads", of: UploadBench.owner, in: .lasting)
        let record = folder.appending(path: "\(id.uuidString).json").path()
        try FileManager.default.setAttributes([.posixPermissions: 0], ofItemAtPath: record)
        let queue = bench.open()

        await queue.resumeAll()
        #expect(await queue.uploads.isEmpty)
        #expect(try bench.stored.count == 2)

        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: record)
        await queue.resumeAll()
        #expect(bench.server.requests.count == 2)
        #expect(try bench.stored.isEmpty)
    }

    @Test
    func aRecordOfAnotherVersionStaysWithItsFile() async throws {
        let bench = try await UploadBench()
        try leave("asset", in: bench)
        let folder = try bench.folder.accounts.folder("uploads", of: UploadBench.owner, in: .lasting)
        try Data(#"{"version": 9}"#.utf8).write(to: folder.appending(path: "\(id.uuidString).json"))

        await bench.open().resumeAll()

        #expect(try bench.stored.count == 2)
    }

    private func allowWriting(_ isAllowed: Bool, in folder: URL) throws {
        try FileManager.default.setAttributes(
            [.posixPermissions: isAllowed ? 0o700 : 0o500], ofItemAtPath: folder.path()
        )
    }
}
