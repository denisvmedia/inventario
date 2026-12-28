import CoreGraphics
import Foundation
import InventarioCore

/// Where the viewer gets its files from.
protocol ViewerFiles: Sendable {
    /// The picture of a file as far as it is in memory.
    func cached(_ file: Attachment) -> CGImage?
    /// A small picture. Nil when the server has none.
    func thumbnail(of file: Attachment) async throws -> CGImage?
    func photo(of file: Attachment) async throws -> CGImage
    /// The complete file under a readable name. The viewer hands it back with `discard`.
    func copy(of file: Attachment) async throws -> URL
    func arrivedBytes(of file: Attachment) -> Int?
    func discard(_ copy: URL)
    /// Gives back the room of files that nobody looks at any more.
    func trim() async
}

/// The files of the open inventory. Complete files and pictures come from its cache, and the copies are in a folder of
/// the account.
final class ViewerStore: ViewerFiles {
    /// The longer side of a photo, in pixels. In memory it takes about 30 MB.
    private static let sharpness = 3200
    /// The cache keeps a file that was used a moment ago.
    private static let pause = Duration.seconds(31)

    private let cache: FileCache
    private let folder: @Sendable () throws -> URL
    private let cleaning: Task<Void, Never>

    /// `folder` makes the folder for the copies, and ends with an error when the account is gone.
    init(_ cache: FileCache, folder: @escaping @Sendable () throws -> URL) {
        self.cache = cache
        self.folder = folder
        cleaning = Task { await Self.clean(folder) }
    }

    convenience init(_ workspace: Workspace) {
        self.init(workspace.files) { [owner = workspace.owner, folders = workspace.active.folders] in
            try folders.folder("viewer", of: owner, in: .cache)
        }
    }

    func cached(_ file: Attachment) -> CGImage? { cache.cached(file.id, .detail) }

    func thumbnail(of file: Attachment) async throws -> CGImage? {
        guard let preview = file.preview else { return nil }
        return try await cache.picture(of: preview, .detail)
    }

    func photo(of file: Attachment) async throws -> CGImage {
        try await cache.picture(ofOriginal: file, longerSide: Self.sharpness)
    }

    func copy(of file: Attachment) async throws -> URL {
        // It would delete a copy that comes too early.
        await cleaning.value
        return try await cache.copy(of: file, in: folder())
    }

    func arrivedBytes(of file: Attachment) -> Int? { cache.arrivedBytes(of: file) }

    func discard(_ copy: URL) { try? FileManager.default.removeItem(at: copy.deletingLastPathComponent()) }

    /// Deletes the copies of a viewer that the end of the app has cut off.
    @concurrent
    private static func clean(_ folder: @Sendable () throws -> URL) async {
        guard let folder = try? folder() else { return }
        for copy in (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? [] {
            try? FileManager.default.removeItem(at: copy)
        }
    }

    /// A film of hundreds of megabytes must not stay until an inventory opens the next time.
    func trim() async {
        try? await Task.sleep(for: Self.pause)
        await cache.trim()
    }
}
