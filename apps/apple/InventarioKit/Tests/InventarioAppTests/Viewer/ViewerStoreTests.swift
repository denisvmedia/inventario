import Foundation
import Testing

@testable import InventarioApp
@testable import InventarioCore

@Suite(.timeLimit(.minutes(1)))
struct ViewerStoreTests {
    /// The app has ended while a viewer had a copy. The next viewer opens a file that is on the device already, so its
    /// copy could be there before the old one is deleted.
    @Test
    func aNewViewerDeletesTheOldCopiesAndKeepsItsOwn() async throws {
        let place = URL.temporaryDirectory.appending(path: "viewer-store-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: place) }
        let (media, copies) = (place.appending(path: "media"), place.appending(path: "viewer"))
        let old = copies.appending(path: "old/Film.mp4")
        for folder in [media, old.deletingLastPathComponent()] {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        }
        try Data("film".utf8).write(to: old)
        try Data("paper".utf8).write(to: media.appending(path: "a-original"))

        let client = AppClient(app: AppInfo(infoDictionary: [:]), device: .iPhone, system: OperatingSystemVersion())
        let connection = Connection(to: try Endpoint("https://inventory.invalid"), on: .inventory, client: client)
        let store = ViewerStore(FileCache(in: media, for: "home", from: connection)) {
            // The cleanup is slow.
            if !Thread.isMainThread { Thread.sleep(forTimeInterval: 0.2) }
            return copies
        }
        let copy = try await store.copy(of: .sample("a", type: "application/pdf", title: "Paper"))

        #expect(copy.lastPathComponent == "Paper.pdf")
        #expect(try Data(contentsOf: copy) == Data("paper".utf8))
        #expect(!FileManager.default.fileExists(atPath: old.path(percentEncoded: false)))

        store.discard(copy)
        #expect(try FileManager.default.contentsOfDirectory(atPath: copies.path(percentEncoded: false)).isEmpty)
    }
}
