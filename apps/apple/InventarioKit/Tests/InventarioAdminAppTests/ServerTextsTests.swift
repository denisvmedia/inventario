import Foundation
import InventarioApp
import Testing

@testable import InventarioAdminApp

struct ServerTextsTests {
    /// The catalogs of both apps have the same keys.
    @Test(arguments: [
        ("en", "Changing servers signs you out."), ("cs", "Změna serveru vás odhlásí."),
        ("ru", "При смене сервера вы выйдете из аккаунта.")
    ])
    func theAdminAppHasItsOwnTexts(language: String, text: String) {
        var warning = LocalizedStringResource.Start.switchWarning
        warning.locale = Locale(identifier: language)
        #expect(String(localized: warning) == text)
    }
}
