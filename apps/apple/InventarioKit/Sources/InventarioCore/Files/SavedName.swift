import Foundation
import UniformTypeIdentifiers

/// The name under which a file of the server is saved and shared.
public enum SavedName {
    /// The most bytes of a name before its extension. A file system takes 255 with it.
    private static let longest = 200
    private static let forbidden: Set<Unicode.Scalar> = ["\\", "/", ":", "*", "?", "\"", "<", ">", "|"]

    /// The title with the extension of the type, unless it has that already. `id` stands in for a title of which
    /// nothing is left. Without an extension the title stays as it is.
    public static func of(title: String, id: String, extension ending: String?) -> String {
        let name = [title, id].lazy.map(clean).first { !$0.allSatisfy { $0 == "." } } ?? "-"
        guard let ending else { return cut(name) }
        let known = ending == "jpg" ? ["jpg", "jpeg"] : [ending]
        for known in known where name.lowercased().hasSuffix(".\(known)") {
            return cut(String(name.dropLast(known.count + 1))) + name.suffix(known.count + 1)
        }
        return "\(cut(name)).\(ending)"
    }

    /// The text without the signs that a file name cannot have on some system.
    private static func clean(_ text: String) -> String {
        var name = String.UnicodeScalarView()
        for sign in text.unicodeScalars {
            let isAllowed = !forbidden.contains(sign) && sign.properties.generalCategory != .control
            name.append(isAllowed ? sign : " ")
        }
        return String(name).trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func cut(_ name: String) -> String {
        var name = name
        while name.utf8.count > longest { name.removeLast() }
        return name
    }
}

extension Attachment {
    /// The name for another app. Other systems find out by its extension what the file is.
    public var fileName: String {
        let type = UTType(mimeType: mimeType)
        let known = type?.tags[.filenameExtension] ?? []
        let own = title.split(separator: ".").last?.lowercased() ?? ""
        // The system prefers "jpeg", and nearly everybody else "jpg".
        let usual = known.contains("jpg") ? "jpg" : type?.preferredFilenameExtension
        return SavedName.of(title: title, id: id, extension: known.contains(own) ? own : usual)
    }
}
