import CoreGraphics
import Foundation
import Synchronization

/// The pictures and files of one inventory, in memory and on this device. A file never changes on the server, so its ID
/// names a copy for good.
///
/// Its methods can be called from the main actor, and they work elsewhere. They end with a `Failure`, or with a
/// `CancellationError` when the task of the caller was canceled or the connection was closed. All who want the same
/// picture or file at the same time wait for one download. It is canceled when none of them waits any more.
public final class FileCache: Sendable {
    private typealias Start = Result<Connection.SignedIn, any Error>

    /// Whoever asks after another sign-in gets a download of their own, because the one of before ends with an error.
    struct Request<File: Hashable & Sendable>: Hashable, Sendable {
        let file: File
        let signIn: Int?
    }

    /// The pauses before each request for a picture. The server sends a placeholder while it makes a size.
    private static let pauses: [Duration] = [.zero, .milliseconds(600), .milliseconds(1600), .milliseconds(3500)]
    private static let largestThumbnail = 6 << 20
    private static let largestFolder = 300 << 20

    private let connection: Connection
    private let inventory: String
    private let store: FileStore
    private let memory: PictureMemory
    private let clock: any Clock<Duration>
    private let hasNoDataLimit: @Sendable () async -> Bool
    let thumbnails = SharedWork<Request<PictureMemory.Key>, CGImage?>()
    let originals = SharedWork<Request<String>, URL>()
    /// How much of each original that is being downloaded has arrived.
    private let arrived = Mutex<[String: Int]>([:])
    let downloads = Gate(limit: 4)
    /// Large files leave a place for the pictures of a list.
    let largeDownloads = Gate(limit: 3)
    /// A large picture needs much memory until it has its final size.
    let decoding = Gate(limit: 1)

    /// `folder` belongs to one account on one server, and all its inventories can share it. It is made when it is
    /// needed. `inventory` is the slug.
    public convenience init(in folder: URL, for inventory: String, from connection: Connection) {
        self.init(
            in: folder, for: inventory, from: connection,
            memory: Int(clamping: ProcessInfo.processInfo.physicalMemory / 64)
        )
    }

    init(
        in folder: URL, for inventory: String, from connection: Connection, memory: Int,
        clock: any Clock<Duration> = ContinuousClock(),
        hasNoDataLimit: @escaping @Sendable () async -> Bool = NetworkLimit.isAbsent
    ) {
        self.connection = connection
        self.inventory = inventory
        self.clock = clock
        self.hasNoDataLimit = hasNoDataLimit
        self.memory = PictureMemory(limit: memory)
        store = FileStore(folder: folder)
    }

    // MARK: Room

    /// Keeps up to 300 MB of the files that were used last, and deletes the others. A file that was used a moment ago
    /// stays in any case. It is for the moment when an inventory opens.
    @concurrent
    public func trim() async { store.trim(to: Self.largestFolder) }

    /// Forgets the decoded pictures, for a device that is short of memory. The files stay.
    public func forgetPictures() { memory.removeAll() }

    // MARK: Small pictures

    /// The picture of a file as far as it is in memory: in this size, or else in the best other one. It is quick
    /// enough for the body of a view, which then has a picture in its first frame.
    public func cached(_ fileID: String, _ size: CoverSize) -> CGImage? {
        memory.closest(to: PictureMemory.Key(fileID: fileID, size: size))
    }

    /// The picture in this size, from memory, from the device or from the server. Nil when the server has none.
    @concurrent
    public func picture(of cover: ItemCover, _ size: CoverSize) async throws -> CGImage? {
        let key = PictureMemory.Key(fileID: cover.fileID, size: size)
        if let picture = memory.picture(key) { return picture }
        let start = await connection.signInNow()
        return try await thumbnails.value(for: Request(file: key, signIn: try? start.get().signIn)) {
            try await self.load(cover, key, start)
        }
    }

    /// `start` is the sign-in that the request has begun with. What is on the device needs none.
    private func load(_ cover: ItemCover, _ key: PictureMemory.Key, _ start: Start) async throws -> CGImage? {
        let name = try Self.name(of: key.fileID, as: key.size.rawValue)
        // The link from the list can have expired. The next request then takes the new one.
        let link = Mutex(cover.thumbnails?.link(for: key.size))
        for pause in Self.pauses {
            if pause > .zero { try await clock.sleep(for: pause) }
            if !store.use(name) {
                do {
                    guard try await download(key, from: link, as: name, start.get()) else { continue }
                } catch Failure.missing {
                    return nil
                }
            }
            if let picture = PictureFile.decode(store.url(name), longerSide: key.size.pixels) {
                memory.keep(picture, as: key)
                return picture
            }
            store.remove(name)
        }
        return nil
    }

    /// False when the server has sent a placeholder, which is no JPEG.
    private func download(
        _ key: PictureMemory.Key, from link: borrowing Mutex<String?>, as name: String, _ start: Connection.SignedIn
    ) async throws -> Bool {
        let source = LinkSource(operation: Files.one, parameters: [inventory, key.fileID]) { answer in
            FileLinks.of(key.fileID, in: answer)?.thumbnails.link(for: key.size)
        }
        guard await downloads.enter() else { throw CancellationError() }
        defer { await downloads.leave() }
        return try await store.store(name, after: isCurrent(start)) { [connection] draft in
            let download = try await connection.fetch(
                Files.thumbnail, at: link.withLock { $0 }, or: source,
                to: Target(file: draft, limit: Self.largestThumbnail), since: start
            )
            link.withLock { $0 = download.link }
            guard download.mimeType == "image/jpeg" else { return false }
            guard PictureFile.hasEnd(draft) else { throw Failure.network }
            return true
        }
    }

    // MARK: Originals

    /// The complete file. Its name has no ending. `trim` can delete it, so whoever needs it for longer than a moment
    /// takes a copy.
    @concurrent
    public func original(of attachment: Attachment) async throws -> URL {
        let name = try Self.originalName(of: attachment)
        let start = await connection.signInNow()
        return try await originals.value(for: Request(file: name, signIn: try? start.get().signIn)) {
            if !self.store.use(name) { try await self.download(attachment, as: name, start.get()) }
            return self.store.url(name)
        }
    }

    /// How many bytes of the complete file have arrived. Nil when it is not being downloaded.
    public func arrivedBytes(of attachment: Attachment) -> Int? {
        guard let name = try? Self.originalName(of: attachment) else { return nil }
        return arrived.withLock { $0[name] }
    }

    /// A copy of the complete file under a readable name, for another app or for a page that shows it for a while. It
    /// is in a new folder inside `folder`, which has to exist, and the caller deletes that. On the disk of a device it
    /// takes no room of its own as long as the cache has the file, too.
    @concurrent
    public func copy(of attachment: Attachment, in folder: URL) async throws -> URL {
        let file = try await original(of: attachment)
        let place = folder.appending(path: UUID().uuidString, directoryHint: .isDirectory)
        let copy = place.appending(path: attachment.fileName, directoryHint: .notDirectory)
        do {
            try FileManager.default.createDirectory(at: place, withIntermediateDirectories: false)
            try FileManager.default.copyItem(at: file, to: copy)
        } catch {
            try? FileManager.default.removeItem(at: place)
            throw Failure.storage
        }
        return copy
    }

    /// The picture of the complete file, with at most `longerSide` pixels on its longer side. Nobody else keeps it, so
    /// it takes memory only as long as the caller holds it. `Failure.unexpected` means that the file is no picture
    /// that the system can read.
    @concurrent
    public func picture(ofOriginal attachment: Attachment, longerSide: Int) async throws -> CGImage {
        let file = try await original(of: attachment)
        guard await decoding.enter() else { throw CancellationError() }
        defer { await decoding.leave() }
        try Task.checkCancellation()
        guard let picture = PictureFile.decode(file, longerSide: longerSide) else { throw Failure.unexpected }
        return picture
    }

    /// Whether the app may load the original although the person has not asked for it: it is here already, the network
    /// has no data limit, or there is no smaller picture to show.
    @concurrent
    public func loadsUnasked(_ attachment: Attachment) async -> Bool {
        if attachment.addresses?.thumbnails.isEmpty == true { return true }
        if let name = try? Self.originalName(of: attachment), store.has(name) { return true }
        return await hasNoDataLimit()
    }

    private func download(_ attachment: Attachment, as name: String, _ start: Connection.SignedIn) async throws {
        let source = LinkSource(operation: Files.one, parameters: [inventory, attachment.id]) { answer in
            FileLinks.of(attachment.id, in: answer)?.original
        }
        guard await largeDownloads.enter() else { throw CancellationError() }
        defer { await largeDownloads.leave() }
        guard await downloads.enter() else { throw CancellationError() }
        defer { await downloads.leave() }
        defer { arrived.withLock { $0[name] = nil } }
        let isStored = try await store.store(name, after: isCurrent(start)) { [connection] draft in
            let target = Target(file: draft) { bytes in self.arrived.withLock { $0[name] = bytes } }
            _ = try await connection.fetch(
                Files.original, at: attachment.addresses?.original, or: source, to: target, since: start
            )
            // The system takes an answer without a length for complete when the connection ends between two parts.
            if let size = attachment.size, let bytes = FileStore.bytes(of: draft), bytes != size {
                throw Failure.network
            }
            return true
        }
        guard isStored else { throw Failure.missing }
    }

    /// Ends with an error when the sign-in is over. The data of the account can be gone then.
    private func isCurrent(_ start: Connection.SignedIn) -> @Sendable () async throws -> Void {
        { [connection] in try await connection.latest(of: start) }
    }

    // MARK: Names

    private static func originalName(of attachment: Attachment) throws(Failure) -> String {
        try name(of: attachment.id, as: "original")
    }

    /// An ID comes from the server, and only a harmless one becomes a part of a path.
    private static func name(of fileID: String, as kind: String) throws(Failure) -> String {
        let isHarmless = fileID.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "-") }
        guard isHarmless, (1...100).contains(fileID.count) else { throw .unexpected }
        return "\(fileID)-\(kind)"
    }
}
