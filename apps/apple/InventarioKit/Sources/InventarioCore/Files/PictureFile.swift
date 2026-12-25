import Foundation
import ImageIO

enum PictureFile {
    /// Whether a JPEG is complete. The server writes every thumbnail itself, and the last two bytes of such a file mark
    /// its end. They are nowhere else in it.
    static func hasEnd(_ file: URL) -> Bool {
        guard let data = try? Data(contentsOf: file, options: .mappedIfSafe) else { return false }
        return data.suffix(2).elementsEqual([0xFF, 0xD9])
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
