import Testing

@testable import InventarioCore

struct AccountTests {
    @Test(arguments: [
        ("Made-up Person", "MP"), ("person", "P"), ("Ann B. Clark", "AB"), ("žofie Dvořák", "ŽD"), ("", "OE"),
        (" ", "OE")
    ])
    func theInitialsStandInForAPicture(name: String, initials: String) {
        #expect(Account(id: "1", name: name, email: "ops@example.org").initials == initials)
    }

    @Test
    func anAccountWithoutANameIsShownByItsEmail() {
        #expect(Account(id: "1", name: "Person", email: "a@example.org").displayName == "Person")
        #expect(Account(id: "1", name: " ", email: "a@example.org").displayName == "a@example.org")
    }
}
