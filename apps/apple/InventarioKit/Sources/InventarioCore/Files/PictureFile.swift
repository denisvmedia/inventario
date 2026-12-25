import Foundation
import ImageIO

enum PictureFile {
    /// Whether a thumbnail is complete. The server writes each one itself, as a JPEG whose last two bytes mark its end.
    /// The data of a picture never has these two.
    static func hasEnd(_ file: URL) -> Bool {
        guard let handle = try? FileHandle(forReadingFrom: file) else { return false }
        defer { try? handle.close() }
        guard let bytes = try? handle.seekToEnd(), bytes >= 2, (try? handle.seek(toOffset: bytes - 2)) != nil else {
            return false
        }
        return (try? handle.readToEnd()) == Data([0xFF, 0xD9])
    }

    /// The picture of a file, upright and with at most `longerSide` pixels on its longer side. Nil when the system
    /// cannot read it.
    ///
    /// The system decodes it here and not when it is first drawn, which would be on the main thread. It never holds the
    /// picture in its full size.
    static func decode(_ file: URL, longerSide: Int) -> CGImage? {
        assert(!Thread.isMainThread, "The interface waits while a picture is decoded")
        let source = CGImageSourceCreateWithURL(file as CFURL, [kCGImageSourceShouldCache: false] as CFDictionary)
        guard let source else { return nil }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true, kCGImageSourceThumbnailMaxPixelSize: longerSide
        ]
        return CGImageSourceCreateThumbnailAtIndex(
            source, CGImageSourceGetPrimaryImageIndex(source), options as CFDictionary
        )
    }
}
