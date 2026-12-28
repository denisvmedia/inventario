import Foundation
import Testing

@testable import InventarioApp
@testable import InventarioCore

@Suite(.timeLimit(.minutes(5)))
struct DeliveryTests {
    @Test
    func onlyTheOpenInventoryCanReceiveFiles() throws {
        let home = Inventory.sample("home")
        var form = TokenForm(TokenNeeds(password: true, code: true), delivery: home)
        #expect(form.token == nil)
        form.password = "sample"
        #expect(form.token == nil)
        form.code = "123456"
        let body = try #require(form.token).body(calendar: .current)
        #expect(body["scope"] == "intake")
        #expect(body["group_id"] == "home")
        #expect(body["name"] == "Paperless-ngx, home")
        #expect(body["current_password"] == "sample")
        #expect(body["totp_code"] == "123456")
    }

    @Test
    func shareKeepsThePrefixAndUsesAPlaceholder() throws {
        let setup = Paperless(try Endpoint("https://example.org/prefix"), inventory: .sample("home"))
        #expect(setup.address == "https://example.org/prefix/api/v1/g/home/intake")
        let lines = setup.instructions.components(separatedBy: "\n")
        #expect(lines.count == 15)
        #expect(lines.first == "URL: \(setup.address)")
        #expect(lines[1] == "Authorization: Bearer <token>")
        #expect(lines.contains(#"amount: {{ custom_fields | get_cf_value("Price", "") }}"#))
        #expect(Set(Paperless.fields.map(\.id)).count == 13)
    }
}
