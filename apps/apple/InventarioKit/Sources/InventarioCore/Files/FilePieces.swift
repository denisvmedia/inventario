import Foundation

extension FileHandle {
    /// Hands out the rest of a file that can be larger than the memory, one piece after the other.
    ///
    /// The system releases what it has read only at the end of a pool. Without one for each piece, the whole file is in
    /// memory at the end of the loop.
    func readPieces(of size: Int = 1 << 20, _ take: (Data) throws -> Void) throws {
        var hasMore = true
        while hasMore {
            try Task.checkCancellation()
            hasMore = try autoreleasepool {
                guard let piece = try read(upToCount: size), !piece.isEmpty else { return false }
                try take(piece)
                return true
            }
        }
    }
}
