import InventarioApp
import InventarioCore
import SwiftUI
import Testing

struct RootViewTests {
    @Test
    func drawsTheNameOfTheApp() throws {
        let app = AppInfo(infoDictionary: ["CFBundleDisplayName": "Inventario"])

        let drawn = try pixels(of: RootView(app: app))

        #expect(try drawn == pixels(of: NotBuiltYet("Inventario")))
        #expect(try drawn != pixels(of: NotBuiltYet("")))
    }

    private func pixels(of view: some View) throws -> Data {
        let image = try #require(ImageRenderer(content: view).cgImage)
        return try #require(image.dataProvider?.data) as Data
    }
}
