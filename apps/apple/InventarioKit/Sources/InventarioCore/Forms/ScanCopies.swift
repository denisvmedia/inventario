import Foundation
import ImageIO
import UniformTypeIdentifiers

/// What the recognition gets of the files of a form: a few of them, and pictures only as large as it needs them. The
/// originals go to the server with the item.
struct ScanCopies: Sendable {
    /// The most pixels on the longer side of a picture.
    static let longerSide = 2048

    private(set) var files: [UploadFile] = []
    private var temporary: [URL] = []

    /// Makes one copy after the other, so that only one picture is in memory. Throws when no file is left.
    @concurrent
    static func make(of files: [FormFile], at place: @Sendable (FormFile.ID) -> URL) async throws -> ScanCopies {
        var copies = ScanCopies()
        do {
            for file in files.filter(\.isScannable).prefix(ScanLimit.files) {
                try Task.checkCancellation()
                try autoreleasepool { try copies.add(file, at: place(file.id)) }
            }
            // A file that is too large must not stop the others.
            guard !copies.files.isEmpty else { throw Failure.tooLarge }
            return copies
        } catch {
            copies.remove()
            throw error
        }
    }

    func remove() {
        for file in temporary { try? FileManager.default.removeItem(at: file) }
    }

    private mutating func add(_ file: FormFile, at original: URL) throws {
        if file.isPhoto, let picture = PictureFile.decode(original, longerSide: Self.longerSide) {
            let copy = TemporaryFile.photo.url()
            temporary.append(copy)
            guard Self.write(picture, to: copy) else { throw Failure.storage }
            let name = URL(filePath: file.title).deletingPathExtension().lastPathComponent
            files.append(UploadFile(copy, name: name + ".jpg", mimeType: "image/jpeg", field: Self.field))
        } else {
            let size = try? original.resourceValues(forKeys: [.fileSizeKey]).fileSize
            guard let size, size > 0, size <= ScanLimit.bytesOfFile else { return }
            files.append(UploadFile(original, name: file.title, mimeType: file.mimeType, field: Self.field))
        }
    }

    private static let field = "photos"

    private static func write(_ picture: CGImage, to file: URL) -> Bool {
        let type = UTType.jpeg.identifier as CFString
        guard let output = CGImageDestinationCreateWithURL(file as CFURL, type, 1, nil) else { return false }
        let quality = [kCGImageDestinationLossyCompressionQuality: 0.88] as CFDictionary
        CGImageDestinationAddImage(output, picture, quality)
        return CGImageDestinationFinalize(output)
    }
}

extension FormFile {
    private static let scannable: Set<String> = [
        "image/jpeg", "image/png", "image/webp", "image/heic", "image/heif", "application/pdf"
    ]
    private static let reviewable: Set<String> = ["image/jpeg", "image/png", "application/pdf"]

    /// Whether the recognition can read it. One that is on the server already has no copy here to send.
    public var isScannable: Bool { attachment == nil && Self.scannable.contains(mimeType) }
    /// Whether the server can make drafts from it.
    public var isReviewable: Bool { Self.reviewable.contains(mimeType) }
}
