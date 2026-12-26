import Foundation
import Synchronization
import Testing

@testable import InventarioCore

@Suite(.timeLimit(.minutes(5)))
struct FilePiecesTests {
    /// What the process has in memory now, in megabytes.
    private func footprint() -> Int {
        var info = task_vm_info_data_t()
        var count = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<natural_t>.size)
        let result = withUnsafeMutablePointer(to: &info) { info in
            info.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &count)
            }
        }
        return result == KERN_SUCCESS ? Int(info.phys_footprint) >> 20 : .max
    }

    /// The other tests of this process need memory, too, but nothing near the size of this file.
    @Test
    func aLargeFileIsNeverInMemory() async throws {
        let folder = try Folder()
        let file = folder.file("large")
        try Data().write(to: file)
        let size = 600 << 20
        // It has a size and takes no room on the disk.
        try FileHandle(forWritingTo: file).truncate(atOffset: UInt64(size))
        let before = footprint()
        var (read, most) = (0, 0)

        try FileHandle(forReadingFrom: file).readPieces { piece in
            read += piece.count
            if read % (50 << 20) == 0 { most = max(most, footprint()) }
        }

        #expect(read == size)
        #expect(most - before < 300, "The pieces stay in memory")
    }

    @Test
    func thePiecesAreTheFile() async throws {
        let folder = try Folder()
        let file = folder.file("file")
        try Data("0123456789".utf8).write(to: file)
        var pieces: [String] = []

        try FileHandle(forReadingFrom: file).readPieces(of: 4) { pieces.append(String(decoding: $0, as: UTF8.self)) }

        #expect(pieces == ["0123", "4567", "89"])
    }

    @Test
    func aCanceledTaskStopsReading() async throws {
        let folder = try Folder()
        let file = folder.file("file")
        try Data("0123456789".utf8).write(to: file)
        let count = Mutex(0)

        let work = Task {
            try FileHandle(forReadingFrom: file).readPieces(of: 1) { _ in
                count.withLock { $0 += 1 }
                withUnsafeCurrentTask { $0?.cancel() }
            }
        }

        await #expect(throws: CancellationError.self) { try await work.value }
        #expect(count.withLock { $0 } == 1)
    }
}
