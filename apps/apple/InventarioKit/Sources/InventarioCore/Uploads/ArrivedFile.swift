import CryptoKit
import Foundation

/// A file in the list of the server, as far as an upload looks at it to find its own copy.
struct ArrivedFile: Sendable {
    let id: String
    let sha256: String
    let isAttached: Bool
    /// When the server has got it. Nil when the server does not say it.
    let added: Date?

    /// How far the clocks of the device and the server may be apart.
    private static let clocks: TimeInterval = 600

    /// The id of the copy that an upload has left on the server, although nobody has heard the answer. It has the same
    /// content, is attached to nothing and came after the upload first `tried`. The files in `taken` are those of the
    /// other uploads that wait.
    static func copy(
        in files: [ArrivedFile], sha256: String, tried: Date, taken: Set<String>
    ) -> String? {
        files.first { file in
            file.sha256 == sha256 && !file.isAttached && !file.isOlder(than: tried) && !taken.contains(file.id)
        }?.id
    }

    /// Whether it was there before the upload began. The lists begin with the newest files, so everything after it was
    /// there, too.
    func isOlder(than tried: Date) -> Bool {
        guard let added else { return true }
        return added < tried.addingTimeInterval(-Self.clocks)
    }

    /// The checksum of a file that can be larger than the memory.
    @concurrent
    static func sha256(of file: URL) async throws -> String {
        do {
            let input = try FileHandle(forReadingFrom: file)
            defer { try? input.close() }
            var hash = SHA256()
            while let data = try input.read(upToCount: 1 << 20), !data.isEmpty {
                try Task.checkCancellation()
                hash.update(data: data)
            }
            return hash.finalize().map { String(format: "%02x", $0) }.joined()
        } catch {
            throw error is CancellationError ? error : Failure.storage
        }
    }
}

extension ArrivedFile: WireModel {
    enum Field: String, CaseIterable {
        case sha256, links
        case added = "created_at"
    }

    static let schemas = [WireSchema("models.FileEntity", Field.allCases)]

    init(_ row: JSONValue) throws(Failure) {
        let data = row["attributes"].isNull ? row : row["attributes"]
        id = try row.needed("id")
        sha256 = data[Field.sha256].text
        isAttached = !data[Field.links].list.isEmpty
        added = Date(moment: data[Field.added].text)
    }
}
