import SwiftUI
import Testing

@testable import InventarioApp
@testable import InventarioCore

/// Runs inside the app, because only a window has text fields that take a text. On iOS 26 a field misses a value that
/// changes and goes back in one update.
@MainActor
struct ItemFormTests {
    @Test(.timeLimit(.minutes(1)))
    func aNoteEndsAtTheLimitOfTheServer() async throws {
        let item = try Item(
            ["data": ["id": "1", "attributes": ["name": "Bicycle", "status": "lost", "count": 1, "revision": 3]]]
        )
        let window = try HostedWindow(StatusSheet(item, currency: "CZK") { _ in })
        defer { window.close() }
        try await wait { window.inputs.count == 1 }
        let note = window.inputs[0]
        #expect(note.becomeFirstResponder())
        let longest = "Two\nlines" + String(repeating: "a", count: StatusChange.longestNote - 9)
        note.insertText(longest)
        try await wait { note.entered == longest }

        note.insertText("b")

        try await wait { note.entered == longest }
    }

    @Test(.timeLimit(.minutes(1)))
    func aTitleEndsAtTheLimitOfTheServer() async throws {
        let window = try HostedWindow(LinkSheet { _, _ in })
        defer { window.close() }
        try await wait { window.inputs.count == 2 }
        let title = window.inputs[1]
        #expect(title.becomeFirstResponder())

        title.insertText(String(repeating: "a", count: 300))

        try await wait { title.entered == String(repeating: "a", count: 255) }
    }
}
