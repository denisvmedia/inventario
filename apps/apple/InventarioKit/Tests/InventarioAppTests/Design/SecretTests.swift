import SwiftUI
import Testing

@testable import InventarioApp

struct SecretTests {
    /// The system takes a picture of the app when it leaves the screen.
    @Test(arguments: [ScenePhase.active, .inactive, .background])
    func aSecretIsOnlyOnTheScreenOfAnAppInFront(phase: ScenePhase) throws {
        let row = SecretRow(name: .Account.setupKey, secret: "KEY").frame(width: 300).environment(\.scenePhase, phase)

        #expect(try isDrawn(row) == (phase == .active))
    }

    /// Whether anything of the view is to be seen. `cgImage` of the renderer would need the graphics processor, which
    /// a busy Mac can take minutes to give to a simulator.
    private func isDrawn(_ view: some View) throws -> Bool {
        var canvas: CGContext?
        ImageRenderer(content: view).render { size, draw in
            canvas = CGContext(
                data: nil, width: Int(size.width), height: Int(size.height), bitsPerComponent: 8, bytesPerRow: 0,
                space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            )
            if let canvas { draw(canvas) }
        }
        let drawn = try #require(canvas)
        let points = UnsafeRawBufferPointer(start: try #require(drawn.data), count: drawn.bytesPerRow * drawn.height)
        return points.contains { $0 > 0 }
    }
}
