import Foundation
import InventarioCore
import Testing
import UIKit

@testable import InventarioApp

struct AppSettingsTests {
    @Test(arguments: [
        ("en", "https://denisvmedia.github.io/inventario/edge/ios/#privacy"),
        ("cs", "https://denisvmedia.github.io/inventario/edge/cs/ios/#privacy"),
        ("ru", "https://denisvmedia.github.io/inventario/edge/ru/ios/#privacy"),
        (nil, "https://denisvmedia.github.io/inventario/edge/ios/#privacy")
    ])
    func thePrivacyPolicyIsInTheLanguageOfTheApp(language: String?, address: String) {
        #expect(GuidePage.inventory.privacy(in: language)?.absoluteString == address)
    }

    @Test
    func aSecretStaysOnThisDeviceAndGoesAway() throws {
        let clipboard = UIPasteboard.withUniqueName()
        defer { UIPasteboard.remove(withName: clipboard.name) }

        clipboard.setSecret("made-up")
        #expect(clipboard.string == "made-up")

        clipboard.setSecret("made-up", now: .now.addingTimeInterval(-UIPasteboard.secretLifetime - 1))
        #expect(clipboard.string == nil)
    }
}
