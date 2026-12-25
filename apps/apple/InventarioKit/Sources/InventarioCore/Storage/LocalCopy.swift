import Foundation

/// One value that the app keeps on the device for an account, in a file of its own.
///
/// Losing it is never an error for the person: a value that cannot be written or read is not there.
public struct LocalCopy<Value: Codable & Sendable>: Sendable {
    private let folders: AccountFolders
    private let owner: DataOwner
    private let name: String

    /// `name` is a part of the source code. Two kinds of values never have the same one.
    public init(_ name: String, of owner: DataOwner, in folders: AccountFolders) {
        self.folders = folders
        self.owner = owner
        self.name = name
    }

    /// Nil also for a file of a version that kept something else under the name.
    public func read() -> Value? {
        // parity-ops: none, it reads a file that the app has written
        guard let file = try? file(), let data = try? Data(contentsOf: file) else { return nil }
        return try? JSONDecoder().decode(Value.self, from: data)
    }

    public func write(_ value: Value) {
        guard let file = try? file(), let data = try? JSONEncoder().encode(value) else { return }
        try? data.write(to: file, options: .atomic)
    }

    public func delete() {
        guard let file = try? file() else { return }
        try? FileManager.default.removeItem(at: file)
    }

    private func file() throws(Failure) -> URL {
        try folders.folder("copies", of: owner, in: .lasting).appending(path: "\(name).json")
    }
}
