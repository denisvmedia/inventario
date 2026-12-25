import SwiftUI
import Testing

@testable import InventarioApp

struct SecretTests {
    /// The system takes a picture of the app when it leaves the screen.
    @Test(arguments: [ScenePhase.active, .inactive, .background])
    func aSecretIsOnlyOnTheScreenOfAnAppInFront(phase: ScenePhase) throws {
        let row = SecretRow(name: .Account.setupKey, secret: "KEY").frame(width: 300).environment(\.scenePhase, phase)

        let picture = try #require(ImageRenderer(content: row).cgImage)

        #expect(try hasContent(picture) == (phase == .active))
    }

    /// Whether a point of the picture is not transparent.
    private func hasContent(_ picture: CGImage) throws -> Bool {
        var points = [UInt8](repeating: 0, count: picture.width * picture.height)
        let isDrawn = points.withUnsafeMutableBytes { bytes in
            let context = CGContext(
                data: bytes.baseAddress, width: picture.width, height: picture.height, bitsPerComponent: 8,
                bytesPerRow: picture.width, space: CGColorSpaceCreateDeviceGray(),
                bitmapInfo: CGImageAlphaInfo.alphaOnly.rawValue
            )
            context?.draw(picture, in: CGRect(x: 0, y: 0, width: picture.width, height: picture.height))
            return context != nil
        }
        try #require(isDrawn)
        return points.contains { $0 > 0 }
    }
}
