import CoreGraphics
import Synchronization

/// Decoded pictures, up to a number of bytes. The one that was used longest ago goes first.
///
/// A view reads it while it builds its body, so it is no actor. `NSCache` is not `Sendable`, and nobody can tell what
/// it drops and when.
final class PictureMemory: Sendable {
    struct Key: Hashable, Sendable {
        let fileID: String
        let size: CoverSize
    }

    private struct Entry {
        let picture: CGImage
        var lastUse: Int
    }

    private struct State {
        var entries: [Key: Entry] = [:]
        var bytes = 0
        /// Counts the uses.
        var uses = 0

        mutating func use(_ key: Key) -> CGImage? {
            uses += 1
            entries[key]?.lastUse = uses
            return entries[key]?.picture
        }

        mutating func remove(_ key: Key) {
            if let entry = entries.removeValue(forKey: key) { bytes -= entry.picture.bytes }
        }
    }

    private let limit: Int
    private let state = Mutex(State())

    init(limit: Int) {
        self.limit = limit
    }

    var bytes: Int { state.withLock { $0.bytes } }

    func picture(_ key: Key) -> CGImage? { state.withLock { $0.use(key) } }

    /// The picture in this size, or in the largest other one.
    func closest(to key: Key) -> CGImage? {
        state.withLock { state in
            let sizes = [key.size] + CoverSize.allCases.reversed()
            let known = sizes.lazy.map { Key(fileID: key.fileID, size: $0) }.first { state.entries[$0] != nil }
            return known.flatMap { state.use($0) }
        }
    }

    /// A picture that is larger than the limit is not kept.
    func keep(_ picture: CGImage, as key: Key) {
        state.withLock { state in
            state.remove(key)
            state.uses += 1
            state.entries[key] = Entry(picture: picture, lastUse: state.uses)
            state.bytes += picture.bytes
            while state.bytes > limit, let oldest = state.entries.min(by: { $0.value.lastUse < $1.value.lastUse }) {
                state.remove(oldest.key)
            }
        }
    }

    func removeAll() { state.withLock { $0 = State() } }
}

extension CGImage {
    fileprivate var bytes: Int { bytesPerRow * height }
}
