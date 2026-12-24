import Foundation

/// Tells whether the app is new on this device.
///
/// Keychain items outlive the removal of an app, and an encrypted backup brings them back to the device it was made
/// on. Their tokens can be long used up by then, and the server ends every session of an account that sends such a
/// token. The mark is a file that is removed with the app and is in no backup, so an app without it has only items of
/// an installation that is gone.
struct Installation: Sendable {
    static let ofThisApp = Installation(mark: .applicationSupportDirectory.appending(path: "installation"))

    let mark: URL

    /// False only when it is certain that there is no mark. An error means that nobody can tell now.
    func isMarked() throws(Failure) -> Bool {
        var info = stat()
        if lstat(mark.path(percentEncoded: false), &info) == 0 { return true }
        guard errno == ENOENT else { throw .storage }
        return false
    }

    /// The mark gets its name last, so there is never one that a backup would contain. It has no protection, because
    /// the app can run before the first unlock of the device.
    func setMark() throws(Failure) {
        let folder = mark.deletingLastPathComponent()
        var draft = folder.appending(path: ".\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: draft) }
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            try Data().write(to: draft, options: .noFileProtection)
            var values = URLResourceValues()
            values.isExcludedFromBackup = true
            try draft.setResourceValues(values)
            try FileManager.default.moveItem(at: draft, to: mark)
        } catch {
            throw .storage
        }
    }
}
