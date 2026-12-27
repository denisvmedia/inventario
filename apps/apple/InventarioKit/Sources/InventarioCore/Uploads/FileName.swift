import Foundation
import UniformTypeIdentifiers

/// The names of files that come from other apps.
public enum FileName {
    /// More code points than any file system takes, and few enough for the server.
    private static let limit = 200

    /// The names of files without one, in the language of the person.
    public struct Defaults: Sendable {
        let photo: String
        let document: String

        public init(photo: String, document: String) {
            self.photo = photo
            self.document = document
        }

        /// The name of a photo of this type, such as "Photo.heic". The system would prefer "jpeg", which no camera
        /// writes.
        func photo(_ mimeType: String) -> String {
            let type = UTType(mimeType: mimeType)
            return "\(photo).\(type == .jpeg ? "jpg" : type?.preferredFilenameExtension ?? "jpg")"
        }
    }

    /// The name that a file gets on the server. `name` is the one that the other app gives. `photo` and `document` are
    /// for a file without one.
    static func staged(_ name: String, isPhoto: Bool, photo: String, document: String) -> String {
        let last = name.split(separator: /[\/\\]/, omittingEmptySubsequences: false).last ?? ""
        let plain = last.unicodeScalars.filter { $0.properties.generalCategory != .control }
        let short = shortened(String(String.UnicodeScalarView(plain)))
        // A photo library can call a photo by its number.
        let base = short.lastIndex(of: ".").map { short[..<$0] } ?? short[...]
        if isPhoto, base.allSatisfy(\.isWholeNumber) { return photo }
        return short.isBlank ? document : short
    }

    /// What is too long goes before the extension, by which other apps know the type.
    private static func shortened(_ name: String) -> String {
        let end = name.firstMatch(of: /\.[A-Za-z0-9]{1,10}$/).map { String($0.output) } ?? ""
        return String(name.dropLast(end.count)).cut(to: limit - end.count) + end
    }

    static func mimeType(of file: URL) -> String {
        UTType(filenameExtension: file.pathExtension)?.preferredMIMEType ?? "application/octet-stream"
    }
}
