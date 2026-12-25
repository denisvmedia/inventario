import Foundation

@testable import InventarioCore

/// A folder that goes away with the test.
final class Folder: Sendable {
    let url: URL

    init() throws {
        url = .temporaryDirectory.appending(path: "core-tests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
    }

    deinit { try? FileManager.default.removeItem(at: url) }

    var names: [String] { get throws { try Self.names(in: url) } }

    static func names(in url: URL) throws -> [String] {
        try FileManager.default.contentsOfDirectory(atPath: url.path(percentEncoded: false)).sorted()
    }

    /// The folders of the accounts in here, as a new start of the app opens them.
    var accounts: AccountFolders { AccountFolders(lasting: file("lasting"), cache: file("cache")) }

    func file(_ name: String) -> URL { url.appending(path: name) }
    func text(_ name: String) throws -> String { try String(contentsOf: file(name), encoding: .utf8) }
}
