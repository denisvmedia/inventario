import Foundation

/// A file of this device that is sent to the server.
public struct UploadFile: Sendable {
    /// The name of the form field that the server reads.
    let field: String
    let url: URL
    let name: String
    let mimeType: String

    public init(_ url: URL, name: String, mimeType: String, field: String = "file") {
        self.field = field
        self.url = url
        self.name = name
        self.mimeType = mimeType
    }
}

/// The body of an upload, written to a file so that a large file is never in memory.
struct MultipartForm: Sendable {
    let url: URL
    let contentType: String

    private static let chunk = 1 << 20
    private static let prefix = "upload-"

    /// The caller removes the file after the request.
    @concurrent
    static func write(_ files: [UploadFile]) async throws -> MultipartForm {
        let boundary = UUID().uuidString
        let url = URL.temporaryDirectory.appending(path: prefix + boundary)
        let form = MultipartForm(url: url, contentType: "multipart/form-data; boundary=\(boundary)")
        do {
            try write(files, to: url, boundary: boundary)
            return form
        } catch {
            form.remove()
            throw error is CancellationError ? error : Failure.storage
        }
    }

    func remove() {
        try? FileManager.default.removeItem(at: url)
    }

    /// Removes the forms of an app that has ended during an upload. They hold copies of private files, and the system
    /// empties the folder only when it needs the space. Nothing may be on its way at this moment.
    static func removeLeftovers(in folder: URL = .temporaryDirectory) {
        let files = FileManager.default
        for name in (try? files.contentsOfDirectory(atPath: folder.path(percentEncoded: false))) ?? []
        where name.hasPrefix(prefix) && UUID(uuidString: String(name.dropFirst(prefix.count))) != nil {
            try? files.removeItem(at: folder.appending(path: name))
        }
    }

    private static func write(_ files: [UploadFile], to url: URL, boundary: String) throws {
        try Data().write(to: url, options: .withoutOverwriting)
        let output = try FileHandle(forWritingTo: url)
        defer { try? output.close() }
        for file in files {
            try output.write(contentsOf: Data("--\(boundary)\r\n\(head(of: file))\r\n\r\n".utf8))
            let input = try FileHandle(forReadingFrom: file.url)
            defer { try? input.close() }
            while let data = try input.read(upToCount: chunk), !data.isEmpty {
                try Task.checkCancellation()
                try output.write(contentsOf: data)
            }
            try output.write(contentsOf: Data("\r\n".utf8))
        }
        try output.write(contentsOf: Data("--\(boundary)--\r\n".utf8))
    }

    private static func head(of file: UploadFile) -> String {
        let type = isPlain(file.mimeType) ? file.mimeType : "application/octet-stream"
        return "Content-Disposition: form-data; name=\"\(quoted(file.field))\"; filename=\"\(quoted(file.name))\"\r\n"
            + "Content-Type: \(type)"
    }

    /// A quote or a line break in a name would begin another header. Browsers write them like this.
    private static func quoted(_ name: String) -> String {
        name.unicodeScalars.reduce(into: "") { result, scalar in
            switch scalar {
            case "\"": result += "%22"
            case "\r": result += "%0D"
            case "\n": result += "%0A"
            default: result.unicodeScalars.append(scalar)
            }
        }
    }

    private static func isPlain(_ type: String) -> Bool {
        !type.isEmpty && type.unicodeScalars.allSatisfy { (" "..."~").contains($0) }
    }
}
