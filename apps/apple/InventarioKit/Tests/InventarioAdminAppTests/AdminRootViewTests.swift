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
        let image = try #require(ImageRenderer(content: view).cgImage)
        return try #require(image.dataProvider?.data) as Data
    }
}
