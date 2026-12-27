import CoreGraphics
import Foundation
import Synchronization

@testable import InventarioApp
@testable import InventarioCore

/// The files of a viewer without a server. Each file is there at once, unless a test holds it up or lets it fail.
nonisolated final class StubViewerFiles: ViewerFiles {
    struct Answers {
        var photo: Result<CGImage, Failure> = .success(.sample(width: 32))
        var content = Data()
        var failure: Failure?
        var arrived: Int?
        /// What somebody has asked for, such as "photo a".
        var calls: [String] = []
        var copies: Set<URL> = []
        /// Holds up complete files.
        var hold: (@Sendable () async -> Void)?
    }

    private let answers = Mutex(Answers())
    private let folder = URL.temporaryDirectory.appending(path: "viewer-tests-\(UUID().uuidString)")

    deinit { try? FileManager.default.removeItem(at: folder) }

    var now: Answers { answers.withLock { $0 } }

    func change(_ body: (inout Answers) -> Void) { answers.withLock { body(&$0) } }

    private func ask(_ call: String) async throws -> Answers {
        change { $0.calls.append(call) }
        await now.hold?()
        try Task.checkCancellation()
        if let failure = now.failure { throw failure }
        return now
    }

    func cached(_ file: Attachment) -> CGImage? { nil }

    func thumbnail(of file: Attachment) async throws -> CGImage? { .sample(width: 4) }

    func photo(of file: Attachment) async throws -> CGImage { try await ask("photo \(file.id)").photo.get() }

    func copy(of file: Attachment) async throws -> URL {
        let content = try await ask("copy \(file.id)").content
        let copy = folder.appending(path: UUID().uuidString).appending(path: file.fileName)
        try FileManager.default.createDirectory(
            at: copy.deletingLastPathComponent(), withIntermediateDirectories: true
        )
        try content.write(to: copy)
        change { $0.copies.insert(copy) }
        return copy
    }

    func arrivedBytes(of file: Attachment) -> Int? { now.arrived }

    func discard(_ copy: URL) { change { $0.copies.remove(copy) } }

    func trim() async { change { $0.calls.append("trim") } }
}

extension CGImage {
    nonisolated static func sample(width: Int, height: Int = 24) -> CGImage {
        CGContext(
            data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue
        )!.makeImage()!
    }
}

/// Takes the changes of a viewer, or refuses them.
nonisolated final class StubViewerWriter: ViewerWriting {
    private let state = Mutex<(calls: [String], failure: Failure?)>(([], nil))

    var calls: [String] { state.withLock { $0.calls } }
    func refuse(with failure: Failure) { state.withLock { $0.failure = failure } }

    private func take(_ call: String) throws {
        try state.withLock {
            $0.calls.append(call)
            if let failure = $0.failure { throw failure }
        }
    }

    func setCover(_ photo: Attachment.ID, of item: Item.ID, in inventory: Inventory) async throws {
        try take("cover \(photo) of \(item)")
    }

    func unlink(_ file: Attachment, from item: Item.ID, in inventory: Inventory) async throws {
        try take("unlink \(file.id) from \(item)")
    }
}
