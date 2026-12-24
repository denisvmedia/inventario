import InventarioAdminApp
import InventarioCore
import SwiftUI
import Testing

struct AdminRootViewTests {
    @Test
    func draws() throws {
        let app = AppInfo(infoDictionary: ["CFBundleDisplayName": "Inventario Admin"])

        let image = try #require(ImageRenderer(content: AdminRootView(app: app)).cgImage)

        #expect(image.width > 0)
        #expect(image.height > 0)
    }
}
