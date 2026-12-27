import Foundation
import InventarioCore
import Testing

@testable import InventarioAdminApp

struct OperatorTextTests {
    @Test(arguments: [
        ("en", "Platform administrator", "Support agent"), ("cs", "Správce platformy", "Pracovník podpory"),
        ("ru", "Администратор платформы", "Сотрудник поддержки")
    ])
    func eachRoleHasItsName(language: String, admin: String, agent: String) {
        let titles = [OperatorRole.platformAdmin, .supportAgent].map { role in
            var title = role.title
            title.locale = Locale(identifier: language)
            return String(localized: title)
        }
        #expect(titles == [admin, agent])
    }

    @Test
    func theCommandNamesTheOperator() {
        #expect(
            OperatorSignIn.setUpCommand(for: "ops@example.org")
                == "inventario backoffice mfa setup --email ops@example.org"
        )
    }
}
