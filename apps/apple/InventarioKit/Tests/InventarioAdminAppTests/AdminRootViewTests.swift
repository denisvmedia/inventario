import InventarioAdminApp
import InventarioApp
import InventarioCore
import SwiftUI
import Testing

struct AdminRootViewTests {
    @Test
    func drawsTheNameOfTheApp() throws {
        let app = AppInfo(infoDictionary: ["CFBundleDisplayName": "Inventario Admin"])

        let drawn = try pixels(of: AdminRootView(app: app))

        #expect(try drawn == pixels(of: NotBuiltYet("Inventario Admin")))
        #expect(try drawn != pixels(of: NotBuiltYet("")))
    }

    private func pixels(of view: some View) throws -> Data {
        // The image that the renderer makes can lack its data on a busy simulator. A bitmap of the test always has it.
        var pixels: Data?
        ImageRenderer(content: view).render { size, draw in
            let width = Int(size.width.rounded(.up)), height = Int(size.height.rounded(.up))
            guard let bitmap = CGContext(
                data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
                space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            ) else { return }
            bitmap.clear(CGRect(x: 0, y: 0, width: width, height: height))
            draw(bitmap)
            pixels = bitmap.data.map { Data(bytes: $0, count: width * 4 * height) }
        }
        return try #require(pixels)
    }
}
