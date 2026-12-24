import InventarioCore
import Testing

struct AppInfoTests {
    @Test
    func readsTheInfoDictionary() {
        let app = AppInfo(infoDictionary: [
            "CFBundleDisplayName": "Inventario",
            "CFBundleShortVersionString": "0.1.0",
            "CFBundleVersion": "1"
        ])

        #expect(app.name == "Inventario")
        #expect(app.version == "0.1.0")
        #expect(app.build == "1")
    }

    @Test
    func missingKeysAreEmpty() {
        let app = AppInfo(infoDictionary: [:])

        #expect(app.name.isEmpty)
        #expect(app.version.isEmpty)
        #expect(app.build.isEmpty)
    }
}
