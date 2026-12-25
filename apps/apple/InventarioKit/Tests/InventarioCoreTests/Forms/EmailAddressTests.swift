import InventarioCore
import Testing

struct EmailAddressTests {
    @Test(arguments: [
        ("me@shop.example", true), (" me@shop.example ", true), ("me@localhost", true), ("@shop", false),
        ("me@", false), ("me", false), ("me @shop.example", false), ("", false)
    ])
    func anAddressHasANameAndAHost(text: String, isAddress: Bool) {
        #expect(text.isEmailAddress == isAddress)
    }
}
