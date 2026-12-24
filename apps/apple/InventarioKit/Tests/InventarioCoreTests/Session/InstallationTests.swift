import Foundation
import Testing

@testable import InventarioCore

struct InstallationTests {
    @Test
    func theMarkStays() throws {
        let folder = try Folder()
        let installation = Installation(mark: folder.file("no/such/folder/mark"))
        #expect(try !installation.isMarked())

        try installation.setMark()

        #expect(try installation.isMarked())
        let names = try FileManager.default.contentsOfDirectory(atPath: folder.file("no/such/folder").path())
        #expect(names == ["mark"])
    }

    /// Otherwise a restored backup would bring it back together with old tokens.
    @Test
    func theMarkIsInNoBackup() throws {
        let folder = try Folder()
        try Installation(mark: folder.file("mark")).setMark()

        let values = try folder.file("mark").resourceValues(forKeys: [.isExcludedFromBackupKey])
        #expect(values.isExcludedFromBackup == true)
    }

    @Test
    func aMarkThatNobodyMayReadIsStillThere() throws {
        let folder = try Folder()
        let installation = Installation(mark: folder.file("mark"))
        try installation.setMark()
        try FileManager.default.setAttributes([.posixPermissions: 0], ofItemAtPath: folder.file("mark").path())

        #expect(try installation.isMarked())
    }

    @Test
    func aPlaceThatCannotBeReadIsNotAMissingMark() throws {
        let folder = try Folder()
        try Data().write(to: folder.file("file"))

        #expect(throws: Failure.storage) { try Installation(mark: folder.file("file/mark")).isMarked() }
    }
}
