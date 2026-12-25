import Foundation
import ImageIO

enum PictureFile {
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
