import InventarioApp
import InventarioCore
import SwiftUI
import Testing

struct RootViewTests {
    @Test
    func draws() throws {
        let app = AppInfo(infoDictionary: ["CFBundleDisplayName": "Inventario"])

        let image = try #require(ImageRenderer(content: RootView(app: app)).cgImage)

        #expect(image.width > 0)
        #expect(image.height > 0)
    }
}
