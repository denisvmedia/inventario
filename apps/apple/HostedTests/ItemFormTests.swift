import SwiftUI
import Testing
import UIKit

@testable import InventarioApp
@testable import InventarioCore

/// Runs inside the app, because only a window has text fields that take a text.
@MainActor
struct ItemFormTests {
    @Observable
    final class Page {
        var note = "" {
            didSet { if note.count > 8 { note = String(note.prefix(8)) } }
        }
    }

    private struct Sample: View {
        @Bindable var page: Page

        var body: some View {
            Form { NoteRow(name: "Note", text: $page.note) }
        }
    }

    private let window: UIWindow

    init() throws {
        let scene = try #require(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        window = UIWindow(windowScene: scene)
    }

    private func show(_ view: some View) {
        window.rootViewController = UIHostingController(rootView: view)
        window.makeKeyAndVisible()
    }

    private func wait(until isMet: () -> Bool) async throws {
        for _ in 0..<100 where !isMet() { try await Task.sleep(for: .milliseconds(100)) }
    }

    private func views<Kind: UIView>(_ kind: Kind.Type, in view: UIView) -> [Kind] {
        (view as? Kind).map { [$0] } ?? view.subviews.flatMap { views(kind, in: $0) }
    }

    /// On iOS 26 a field misses a value that changes and goes back in one update.
    @Test
    func aNoteEndsAtTheLimitOfTheServer() async throws {
        defer { window.isHidden = true }
        let item = try Item(
            ["data": ["id": "1", "attributes": ["name": "Bicycle", "status": "lost", "count": 1, "revision": 3]]]
        )
        show(StatusSheet(item, currency: "CZK") { _ in })
        try await wait { !views(UITextView.self, in: window).isEmpty }
        let note = try #require(views(UITextView.self, in: window).first)
        #expect(note.becomeFirstResponder())
        note.insertText(String(repeating: "a", count: StatusChange.longestNote))
        try await wait { note.text.count == StatusChange.longestNote }

        note.insertText("b")

        try await wait { !note.text.contains("b") }
        #expect(note.text == String(repeating: "a", count: StatusChange.longestNote))
    }

    /// The pauses between two keys are in milliseconds. A busy app gets several keys almost at once.
    @Test(arguments: [0, 1, 4])
    func aNoteLosesNoKey(pause: Int) async throws {
        defer { window.isHidden = true }
        let page = Page()
        show(Sample(page: page))
        try await wait { !views(UITextView.self, in: window).isEmpty }
        let note = try #require(views(UITextView.self, in: window).first)
        #expect(note.becomeFirstResponder())
        var wrong: [String] = []

        for keys in ["abcdef", "abcdefghij"] + Array(repeating: "abcdefgh", count: 20) {
            for key in keys {
                note.insertText(String(key))
                if pause > 0 { try await Task.sleep(for: .milliseconds(pause)) }
            }
            try await Task.sleep(for: .milliseconds(200))
            let right = String(keys.prefix(8))
            if note.text != right || page.note != right {
                wrong.append("\(note.text ?? "") on the screen, \(page.note) in the form")
            }

            page.note = ""
            try await wait { note.text == "" }
        }
        #expect(wrong.isEmpty)
    }

    @Test
    func aTitleEndsAtTheLimitOfTheServer() async throws {
        defer { window.isHidden = true }
        show(LinkSheet { _, _ in })
        try await wait { views(UITextField.self, in: window).count == 2 }
        let title = try #require(views(UITextField.self, in: window).last)
        #expect(title.becomeFirstResponder())

        title.insertText(String(repeating: "a", count: 300))

        try await wait { title.text?.count == 255 }
        #expect(title.text?.count == 255)
    }
}
