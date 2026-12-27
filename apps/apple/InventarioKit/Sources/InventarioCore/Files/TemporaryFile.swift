import Foundation

/// A file that is needed only for a moment, such as the body of an upload. Whoever makes it removes it. What is left of
/// an app that has ended in the meantime goes away at its next start: it can be a copy of something private, and the
/// system empties the folder only when it needs the space.
public enum TemporaryFile: String, CaseIterable, Sendable {
    /// The body of an upload.
    case form = "upload"
    /// A photo of the account on its way from or to the server.
    case photo
    /// What the person has chosen from their photo library.
    case picked

    /// A place for a new file. Nothing is there yet.
    public func url(in folder: URL = .temporaryDirectory) -> URL {
        folder.appending(path: "\(rawValue)-\(UUID().uuidString)")
    }

    /// Removes what is left of all kinds. Nothing may be on its way at this moment.
    static func removeLeftovers(in folder: URL = .temporaryDirectory) {
        let files = FileManager.default
        for name in (try? files.contentsOfDirectory(atPath: folder.path(percentEncoded: false))) ?? []
        where allCases.contains(where: { $0.isName(name) }) {
            try? files.removeItem(at: folder.appending(path: name))
        }
    }

    private func isName(_ name: String) -> Bool {
        let prefix = rawValue + "-"
        return name.hasPrefix(prefix) && UUID(uuidString: String(name.dropFirst(prefix.count))) != nil
    }
}
