import Foundation
import Testing

@testable import InventarioCore

struct OpeningTests {
    private let home = Inventory.sample("home")
    private let office = Inventory.sample("office")

    @Test
    func theOnlyInventoryOpens() {
        #expect(Opening([home], last: nil, preferred: nil) == .open(home))
        #expect(Opening([home], last: "gone", preferred: nil) == .open(home))
    }

    @Test
    func theLastOneOpensAgainWithoutAQuestionToTheServer() {
        #expect(Opening([home, office], last: "office", preferred: nil) == .open(office))
        #expect(Opening([home, office], last: "office", preferred: "home") == .open(office))
    }

    @Test
    func theVeryFirstStartUsesTheDefaultOfTheAccount() {
        #expect(Opening([home, office], last: nil, preferred: nil) == .askForDefault)
        #expect(Opening([home, office], last: nil, preferred: "office") == .open(office))
        #expect(Opening([home, office], last: nil, preferred: .some(nil)) == .choose)
        #expect(Opening([home, office], last: nil, preferred: "gone") == .choose)
    }

    /// Nobody is taken to another inventory without a word.
    @Test
    func thePersonChoosesWhenTheLastOneIsGone() {
        #expect(Opening([home, office], last: "gone", preferred: "home") == .choose)
        #expect(Opening([], last: "gone", preferred: "home") == .choose)
        #expect(Opening([], last: nil, preferred: nil) == .choose)
    }

    @Test
    func theDeviceRemembersEverythingOfAnInventory() throws {
        let folder = try Folder()
        let owner = DataOwner(scope: "scope", account: "user")
        let value = RememberedInventories(inventories: [home, office], last: "office")
        LocalCopy("inventories", of: owner, in: folder.accounts).write(value)

        #expect(LocalCopy<RememberedInventories>("inventories", of: owner, in: folder.accounts).read() == value)
    }
}
