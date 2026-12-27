import Foundation
import Testing

@testable import InventarioCore

struct AccountFoldersTests {
    private let home = DataOwner(scope: "home", account: "one")
    private let folder: Folder
    private let folders: AccountFolders

    init() throws {
        folder = try Folder()
        folders = folder.accounts
    }

    /// Writes a file and returns it.
    private func file(of owner: DataOwner, in place: AccountFolders.Place = .lasting) throws -> URL {
        let file = try folders.folder("notes", of: owner, in: place).appending(path: "note")
        try Data("text".utf8).write(to: file)
        return file
    }

    private func exists(_ file: URL) -> Bool {
        FileManager.default.fileExists(atPath: file.path(percentEncoded: false))
    }

    @Test(arguments: AccountFolders.Place.allCases)
    func onlyTheFilesOfTheActiveAccountStay(place: AccountFolders.Place) throws {
        let mine = try file(of: home, in: place)
        let others = try [
            DataOwner(scope: "home", account: "two"), DataOwner(scope: "away", account: "one"),
            DataOwner(scope: "away", account: "two")
        ].map { try file(of: $0, in: place) }

        try folders.keepOnly([.account(home)])

        #expect(exists(mine))
        for other in others { #expect(!exists(other)) }
    }

    /// A cache makes its folder itself, and it goes away with the others.
    @Test
    func aLocationIsWhereTheFolderIs() throws {
        let location = folders.location("files", of: home, in: .cache)
        #expect(!exists(location))
        #expect(try folders.folder("files", of: home, in: .cache).path() == location.path())

        try folders.keepOnly([])

        #expect(!exists(location))
    }

    @Test
    func aKeptScopeKeepsEveryAccountInIt() throws {
        let second = DataOwner(scope: "home", account: "two")
        let away = DataOwner(scope: "away", account: "one")
        let files = try (file(of: home), file(of: second), file(of: away))

        try folders.keepOnly([.scope("home")])

        #expect(exists(files.0))
        #expect(exists(files.1))
        #expect(!exists(files.2))
    }

    /// An operator who acts as a person keeps the files of both.
    @Test
    func severalAccountsCanStay() throws {
        let away = DataOwner(scope: "away", account: "one")
        let files = try (file(of: home), file(of: away), file(of: DataOwner(scope: "away", account: "two")))

        try folders.keepOnly([.account(home), .account(away)])

        #expect(exists(files.0))
        #expect(exists(files.1))
        #expect(!exists(files.2))
    }

    /// A locked folder cannot change its place. Nobody knows which folder is the first, so each has its turn.
    @Test(arguments: [0, 1])
    func aFolderThatStaysDoesNotSaveTheNextOne(locked: Int) throws {
        let others = try ["two", "three"].map { try file(of: DataOwner(scope: "home", account: $0)) }
        try lock(others[locked].deletingLastPathComponent().deletingLastPathComponent(), true)
        defer { unlockAll() }

        #expect(throws: Failure.storage) { try folders.keepOnly([.account(home)]) }

        #expect(others.map(exists) == [locked == 0, locked == 1])
        unlockAll()
        try folders.keepOnly([.account(home)])
        #expect(!others.contains(where: exists))
    }

    /// A folder with a locked file in it can change its place, and nobody can delete it.
    @Test(arguments: ["one", "two"])
    func aFolderThatCannotBeDeletedDoesNotSaveTheNextOne(locked: String) throws {
        let removed = folder.file("cache/accounts/removed")
        for name in ["one", "two"] {
            let folder = removed.appending(path: name)
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            try Data().write(to: folder.appending(path: "note"))
        }
        try lock(removed.appending(path: "\(locked)/note"), true)
        defer { unlockAll() }

        #expect(!folders.deleteRemoved())

        #expect(try Folder.names(in: removed) == [locked])
        unlockAll()
        #expect(folders.deleteRemoved())
        #expect(try Folder.names(in: removed).isEmpty)
    }

    private func lock(_ url: URL, _ isLocked: Bool) throws {
        var (url, values) = (url, URLResourceValues())
        values.isUserImmutable = isLocked
        try url.setResourceValues(values)
    }

    private func unlockAll() {
        FileManager.default.enumerator(at: folder.url, includingPropertiesForKeys: nil)?.forEach { file in
            if let file = file as? URL { try? lock(file, false) }
        }
    }

    /// The mark of the installation is next to the folders, and without it the next start forgets the session.
    @Test
    func nothingOutsideOfTheFoldersIsDeleted() throws {
        let mark = folder.file("lasting/installation")
        _ = try file(of: home)
        try Data().write(to: mark)

        try folders.keepOnly([])

        #expect(exists(mark))
    }

    @Test
    func anAccountThatIsGoneGetsNoFolder() throws {
        try folders.keepOnly([.account(home)])

        _ = try folders.folder("notes", of: home, in: .cache)
        #expect(throws: Failure.storage) {
            try folders.folder("notes", of: DataOwner(scope: "home", account: "two"), in: .cache)
        }
        #expect(throws: Failure.storage) {
            try folders.folder("notes", of: DataOwner(scope: "away", account: "one"), in: .lasting)
        }
    }

    /// After a sign-out nobody knows yet who comes next.
    @Test
    func anybodyInAKeptScopeGetsAFolder() throws {
        try folders.keepOnly([.scope("new")])

        _ = try file(of: DataOwner(scope: "new", account: "two"))
        #expect(throws: Failure.storage) { _ = try file(of: home) }
    }

    @Test(arguments: AccountFolders.Place.allCases)
    func theFilesAreInNoBackup(place: AccountFolders.Place) throws {
        var root = try file(of: home, in: place)
        while root.lastPathComponent != "accounts" { root.deleteLastPathComponent() }

        #expect(try root.resourceValues(forKeys: [.isExcludedFromBackupKey]).isExcludedFromBackup == true)
    }

    /// A folder that lost its mark, for example because another version made it, gets it back.
    @Test
    func theMarkOfTheBackupComesBack() throws {
        let root = folder.file("lasting/accounts")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)

        _ = try folders.folder("notes", of: home, in: .lasting)

        #expect(try root.resourceValues(forKeys: [.isExcludedFromBackupKey]).isExcludedFromBackup == true)
    }

    @Test(arguments: ["../../..", "", "a/b", "."])
    func anIdCannotLeadOutOfTheFolders(id: String) throws {
        let owner = DataOwner(scope: "home", account: id)

        let file = try file(of: owner).standardizedFileURL.path(percentEncoded: false)

        #expect(file.hasPrefix(folder.file("lasting/accounts/").standardizedFileURL.path(percentEncoded: false)))
        #expect(try self.file(of: home).path() != self.file(of: owner).path())
        try folders.keepOnly([.account(home)])
        #expect(!FileManager.default.fileExists(atPath: file))
    }

    @Test
    func idsThatDifferInTheCaseOfALetterAreTwoAccounts() throws {
        let files = try (file(of: home), file(of: DataOwner(scope: "home", account: "ONE")))

        try folders.keepOnly([.account(home)])

        #expect(exists(files.0))
        #expect(!exists(files.1))
    }
}
