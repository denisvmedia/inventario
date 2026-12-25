import Foundation
import Testing

@testable import InventarioCore

struct LocalCopyTests {
    private let owner = DataOwner(scope: "home", account: "one")
    private let folder: Folder
    private let folders: AccountFolders

    init() throws {
        folder = try Folder()
        folders = folder.accounts
    }

    @Test
    func aValueIsThereAtTheNextStart() {
        LocalCopy<[String]>("names", of: owner, in: folders).write(["a"])

        #expect(LocalCopy<[String]>("names", of: owner, in: folder.accounts).read() == ["a"])
    }

    /// The same person on another server, or somebody else on the same one, does not get it.
    @Test(arguments: [DataOwner(scope: "home", account: "two"), DataOwner(scope: "away", account: "one")])
    func nobodyElseGetsIt(other: DataOwner) {
        LocalCopy<[String]>("names", of: owner, in: folders).write(["a"])

        #expect(LocalCopy<[String]>("names", of: other, in: folders).read() == nil)
    }

    @Test
    func anotherFormIsNoValue() {
        LocalCopy<[String]>("names", of: owner, in: folders).write(["a"])

        #expect(LocalCopy<[Int]>("names", of: owner, in: folders).read() == nil)
    }

    @Test
    func aDeletedValueIsGone() {
        let copy = LocalCopy<[String]>("names", of: owner, in: folders)
        copy.write(["a"])

        copy.delete()

        #expect(copy.read() == nil)
    }

    /// The work of a person who has just signed out can still be under way.
    @Test
    func aLateValueOfAnAccountThatIsGoneIsNotWritten() throws {
        let copy = LocalCopy<[String]>("names", of: owner, in: folders)
        try folders.keepOnly([.account(DataOwner(scope: "home", account: "two"))])

        copy.write(["a"])

        #expect(LocalCopy<[String]>("names", of: owner, in: folder.accounts).read() == nil)
    }
}
