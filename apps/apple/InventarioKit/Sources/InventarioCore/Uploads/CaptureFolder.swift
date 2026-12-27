import CoreGraphics
import Foundation

/// The photos that the camera has taken and that nobody has used yet, by what they are for.
///
/// Each one is a file as soon as the camera has delivered it. So none is lost when the app ends while the camera is
/// open: the form or the page that they are for finds them the next time.
public struct CaptureStore: Sendable {
    private let root: @Sendable () throws -> URL

    public init(_ folders: AccountFolders, of owner: DataOwner) {
        root = { try folders.folder("camera", of: owner, in: .lasting) }
    }

    /// For an operator who acts as somebody else: nothing of it is there after the next start.
    public init(borrowedIn folder: URL) {
        root = { folder }
    }

    /// The photos for a form.
    public func folder(for form: ItemForm.Subject) -> CaptureFolder { folder("form \(form.name)") }

    /// The photos for an item or a place that is there.
    public func folder(for target: UploadTarget) -> CaptureFolder {
        folder("\(target.kind.rawValue) \(target.inventory) \(target.entity ?? "")")
    }

    private func folder(_ name: String) -> CaptureFolder {
        CaptureFolder { [root] in
            // The id of an item comes from a server.
            try root().appending(path: AccountFolders.folderName(name), directoryHint: .isDirectory)
        }
    }
}

/// The photos of one use of the camera.
public struct CaptureFolder: Sendable {
    /// A photo as the camera has delivered it, a JPEG.
    public struct Shot: Sendable, Hashable, Identifiable {
        public let url: URL
        /// Its place in the order in which the person has pressed the shutter.
        public let number: Int
        /// Whether it is a photo of a document, which belongs to the documents.
        public let isDocument: Bool

        public var id: URL { url }
    }

    private static let (photo, document) = ("photo", "document")

    fileprivate let place: @Sendable () throws -> URL

    /// The photos that are there, in their order.
    public func shots() -> [Shot] {
        guard let folder = try? place(),
            let names = try? FileManager.default.contentsOfDirectory(atPath: folder.path(percentEncoded: false))
        else { return [] }
        return names.compactMap { name in
            // The name of a file that is only half written looks different.
            guard let parts = name.wholeMatch(of: /([0-9]+) ([a-z]+)\.jpg/), let number = Int(parts.1),
                [Self.photo, Self.document].contains(String(parts.2))
            else { return nil }
            return Shot(url: folder.appending(path: name), number: number, isDocument: parts.2 == Self.document)
        }.sorted { $0.number < $1.number }
    }

    /// Keeps a photo. `number` is higher than those of all photos before it.
    @concurrent
    public func keep(_ jpeg: Data, number: Int, isDocument: Bool) async throws -> Shot {
        do {
            let folder = try place()
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            let url = folder.appending(path: "\(number) \(isDocument ? Self.document : Self.photo).jpg")
            try jpeg.write(to: url, options: .atomic)
            return Shot(url: url, number: number, isDocument: isDocument)
        } catch {
            throw Failure.storage
        }
    }

    public func remove(_ shot: Shot) { try? FileManager.default.removeItem(at: shot.url) }

    public func removeAll() {
        guard let folder = try? place() else { return }
        try? FileManager.default.removeItem(at: folder)
    }

    /// The picture of a photo, upright and with at most `longerSide` pixels on its longer side.
    @concurrent
    public func picture(of shot: Shot, longerSide: Int) async -> CGImage? {
        PictureFile.decode(shot.url, longerSide: longerSide)
    }
}

extension PickedFile {
    /// A photo that the camera of the app has taken. It stays in its folder until the app has it somewhere else.
    public static func shot(_ shot: CaptureFolder.Shot) -> PickedFile {
        PickedFile(isPhoto: true, isDocument: shot.isDocument) { target in
            try FileManager.default.copyItem(at: shot.url, to: target)
            return Label(name: "", mimeType: "image/jpeg")
        } taken: {
            try? FileManager.default.removeItem(at: shot.url)
        }
    }

    /// A page that the document scanner of the system has photographed. `make` writes it as a JPEG to a file.
    public static func page(_ make: @escaping @Sendable (URL) async throws -> Void) -> PickedFile {
        PickedFile(isPhoto: true, isDocument: true) { target in
            try await make(target)
            return Label(name: "", mimeType: "image/jpeg")
        }
    }
}
