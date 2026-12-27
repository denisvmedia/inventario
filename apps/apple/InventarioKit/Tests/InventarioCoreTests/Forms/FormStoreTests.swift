import Foundation
import Testing

@testable import InventarioCore

@Suite(.timeLimit(.minutes(5)))
struct FormStoreTests {
    private let folder: Folder
    private let owner = DataOwner(scope: "scope", account: "user")

    init() throws { folder = try Folder() }

    /// The store of an app that starts now.
    private var store: FormStore { FormStore(folder.accounts, of: owner) }

    private func form(_ name: String = "Drill") -> ItemForm {
        var form = ItemForm(new: UUID(), currency: "EUR")
        form.values.name = name
        return form
    }

    private func open(_ form: ItemForm, in inventory: String = "home") async throws -> FormCopy {
        let copy = store.copy(of: form.subject, in: inventory)
        try await copy.store(form, FormView())
        return copy
    }

    @Test
    func aFormIsThereAfterARestart() async throws {
        let form = form()
        var view = FormView()
        view.sheet = .seller
        view.seller = ["name": "Shop"]
        store.copy(of: form.subject, in: "home").keep(form, view)

        #expect(store.reopened(in: "home") == form.subject)
        let stored = try #require(store.copy(of: form.subject, in: "home").read())
        #expect(stored.form == form)
        #expect(stored.view == view)
    }

    /// Every key keeps the form, and the last one counts.
    @Test
    func theLastOfManyChangesStays() throws {
        var form = form("")
        let copy = store.copy(of: form.subject, in: "home")
        for number in 0..<500 {
            form.values.name = "Drill \(number)"
            copy.keep(form, FormView())
        }
        #expect(copy.read()?.form.values.name == "Drill 499")
    }

    /// A page can go away right after a key, for example with the session.
    @Test
    func theNextCopyHasTheLastKeyOfTheOneBefore() throws {
        for number in 0..<50 {
            let form = form("Drill \(number)")
            store.copy(of: form.subject, in: "home").keep(form, FormView())
            #expect(store.copy(of: form.subject, in: "home").read()?.form == form)
        }
    }

    @Test
    func aFormComesBackWithItsInventory() async throws {
        let (home, office) = (form(), form())
        _ = try await open(home)
        _ = try await open(office, in: "office")

        #expect(store.reopened(in: "home") == home.subject)
        #expect(store.reopened(in: "office") == office.subject)
        #expect(store.reopened(in: "club") == nil)
    }

    @Test
    func theFormThatWasOpenedLastComesFirst() async throws {
        _ = try await open(form("Old"))
        let new = form("New")
        _ = try await open(new)

        #expect(store.reopened(in: "home") == new.subject)
    }

    /// Otherwise the app could not start any more.
    @Test
    func aFormThatEndsTheAppDoesNotComeBackForever() async throws {
        let form = form()
        _ = try await open(form)

        #expect((1...5).map { _ in store.reopened(in: "home") != nil } == [true, true, true, false, false])
        // What was typed is still there. A write alone tells nothing, because the app writes the form at its start.
        let copy = store.copy(of: form.subject, in: "home")
        #expect(copy.read()?.form == form)
        try await copy.store(form, FormView())
        #expect(store.reopened(in: "home") == nil)
        copy.hasStayed()
        copy.keep(form, FormView())
        #expect(store.reopened(in: "home") == form.subject)
    }

    @Test
    func aClosedFormIsGoneWithItsFiles() async throws {
        let form = form()
        let copy = try await open(form)
        let id = UUID()
        try Data("picture".utf8).write(to: copy.newFile(id))
        copy.keep(form, FormView())

        copy.remove()
        // A step of a save can still be under way.
        copy.keep(form, FormView())
        try await copy.store(form, FormView())

        #expect(store.reopened(in: "home") == nil)
        #expect(!FileManager.default.fileExists(atPath: copy.file(id).path(percentEncoded: false)))
        #expect(try Folder.names(in: folder.accounts.folder("forms", of: owner, in: .lasting)).isEmpty)
    }

    /// The work of a page that is gone must not write over the form that the person goes on with.
    @Test
    func onlyTheNewestCopyWrites() async throws {
        let form = form()
        let old = try await open(form)
        let new = store.copy(of: form.subject, in: "home")
        var next = form
        next.values.name = "Hammer"
        try await new.store(next, FormView())

        await #expect(throws: CancellationError.self) { try await old.store(form, FormView()) }
        old.remove()

        #expect(new.read()?.form.values.name == "Hammer")
    }

    @Test
    func aCopyThatWasNotCompleteIsDeleted() async throws {
        let copy = try await open(form())
        let (known, unknown) = (UUID(), UUID())
        for id in [known, unknown] { try Data("picture".utf8).write(to: copy.newFile(id)) }
        let staged = StagedFile(copy.file(known), title: "a.jpg", mimeType: "image/jpeg", isDocument: false)

        copy.removeFiles(except: [FormFile(id: known, staged)])

        #expect(FileManager.default.fileExists(atPath: copy.file(known).path(percentEncoded: false)))
        #expect(!FileManager.default.fileExists(atPath: copy.file(unknown).path(percentEncoded: false)))
        #expect(copy.read() != nil)
    }

    @Test
    func theFormOfAnotherAccountStaysThere() async throws {
        _ = try await open(form())
        #expect(FormStore(folder.accounts, of: DataOwner(scope: "scope", account: "other")).reopened(in: "home") == nil)
    }

    @Test
    func anAccountThatIsGoneGetsNoFolderBack() async throws {
        let accounts = folder.accounts
        let form = form()
        let copy = FormStore(accounts, of: owner).copy(of: form.subject, in: "home")
        try accounts.keepOnly([])

        await #expect(throws: Failure.storage) { try await copy.store(form, FormView()) }
        #expect(throws: Failure.self) { try copy.newFile(UUID()) }
    }

    @Test
    func aBorrowedFormIsNotWithTheOthers() async throws {
        let place = folder.file("borrowed")
        let form = form()
        let copy = FormStore(borrowedIn: place).copy(of: form.subject, in: "home")
        try await copy.store(form, FormView())

        #expect(copy.read()?.form == form)
        #expect(try folder.names == ["borrowed"])
    }
}
