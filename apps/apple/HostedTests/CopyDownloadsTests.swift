import SwiftUI
import Testing
import UIKit

@testable import InventarioApp
@testable import InventarioCore

/// Runs inside the app, because the page that asks for a place needs a window, and the system can put a file only into
/// the folders of an app.
@MainActor
@Suite(.timeLimit(.minutes(5)))
struct CopyDownloadsTests {
    private struct Server: CopyService {
        func personalCopies() async throws -> PersonalCopyList { throw Failure.unexpected }
        func requestPersonalCopy() async throws {}
        func download(_ copy: PersonalCopy, to file: URL) async throws { try Data("archive".utf8).write(to: file) }
    }

    private let copy = PersonalCopy(
        id: "one", state: .done, requested: Date(timeIntervalSince1970: 0), items: 1, bytes: 7
    )
    private let window: UIWindow

    init() throws {
        let scene = try #require(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        window = UIWindow(windowScene: scene)
    }

    @Test
    func theAppKeepsNoArchive() async throws {
        let folder = URL.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let downloads = CopyDownloads(Server()) { folder }
        window.rootViewController = UIHostingController(
            rootView: Color.clear.modifier(CopyPlaceQuestion(downloads: downloads) {})
        )
        window.makeKeyAndVisible()
        defer { window.isHidden = true }
        let others = archives()

        downloads.start(copy)
        try await wait { front.map { !$0.isBeingPresented } ?? false }
        #expect(archives().subtracting(others).count == 1)

        downloads.finish()
        try await wait { front == nil }
        #expect(archives() == others)
    }

    private var front: UIViewController? { window.rootViewController?.presentedViewController }

    /// The paths of all files in the app with the name of the archive.
    private func archives() -> Set<String> {
        let files = FileManager.default.enumerator(atPath: NSHomeDirectory())
        return Set((files?.allObjects as? [String] ?? []).filter { $0.hasSuffix("/" + copy.fileName) })
    }

    private func wait(until condition: () -> Bool) async throws {
        while !condition() { try await Task.sleep(for: .milliseconds(20)) }
    }
}
