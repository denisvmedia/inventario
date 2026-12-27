import Foundation
import ImageIO
import UniformTypeIdentifiers

/// The pictures among the files that a person adds.
enum UploadPicture {
    /// The formats that the server takes. HEIC, in which an iPhone takes its photos, is none of them.
    private static let accepted: [UTType] = [.jpeg, .png, .gif, .webP]

    /// Turns a picture that the server would refuse into a JPEG at the same address. It keeps its place, its date and
    /// the way it is turned. False when the file stays as it is. A damaged picture is a `Failure.photoUnreadable`.
    @concurrent
    static func convert(_ file: URL) async throws -> Bool {
        let jpeg = TemporaryFile.picked.url()
        defer { try? FileManager.default.removeItem(at: jpeg) }
        guard let isWritten = autoreleasepool(invoking: { write(file, to: jpeg) }) else { return false }
        guard isWritten else { throw Failure.photoUnreadable }
        try Task.checkCancellation()
        _ = try FileManager.default.replaceItemAt(file, withItemAt: jpeg)
        return true
    }

    /// Nil for a file that the server takes, or that is no picture.
    private static func write(_ file: URL, to jpeg: URL) -> Bool? {
        let options = [kCGImageSourceShouldCache: false] as CFDictionary
        // The content says what it is, because a name can be wrong.
        guard let source = CGImageSourceCreateWithURL(file as CFURL, options),
            let type = CGImageSourceGetType(source).flatMap({ UTType($0 as String) }),
            type.conforms(to: .image), !accepted.contains(where: type.conforms)
        else { return nil }
        guard let output = CGImageDestinationCreateWithURL(
            jpeg as CFURL, UTType.jpeg.identifier as CFString, 1, nil
        ) else { return false }
        let quality = [kCGImageDestinationLossyCompressionQuality: 0.9] as CFDictionary
        CGImageDestinationAddImageFromSource(output, source, CGImageSourceGetPrimaryImageIndex(source), quality)
        return CGImageDestinationFinalize(output)
    }
}
