import SwiftUI
import Testing

@testable import InventarioApp

/// Runs inside the app, because only there a text field takes keys.
@MainActor
struct FieldRowTests {
    @Observable
    final class Page {
        /// Takes digits only, as the page for a code does.
        var code = "" {
            didSet { if code.contains(where: { !$0.isNumber }) { code.removeAll { !$0.isNumber } } }
        }
        var name = ""
        var password = ""
    }

    private struct Sample: View {
        @Bindable var page: Page
        @FocusState private var focus: Int?

        var body: some View {
            Form {
                FieldRow("Code", text: $page.code, focus: $focus, 1)
                FieldRow("Name", text: $page.name, focus: $focus, 2)
                PasswordRow($page.password, focus: $focus, 3)
            }
        }
    }

    /// The pauses between two keys, in milliseconds. A busy app gets several keys almost at once.
    nonisolated private static let pauses = [0, 1, 4]

    @Test(.timeLimit(.minutes(1)), arguments: ["12345678", "1a2bc34d"], pauses)
    func aCodeHasEachDigit(keys: String, pause: Int) async throws {
        try await type(keys, pause, into: 0, \.code, for: keys.filter(\.isNumber))
    }

    @Test(.timeLimit(.minutes(1)), arguments: pauses)
    func aNameHasEachLetterButNoTab(pause: Int) async throws {
        try await type("abc\tdef", pause, into: 1, \.name, for: "abcdef")
    }

    @Test(.timeLimit(.minutes(1)), arguments: pauses)
    func aPasswordHasEachLetterButNoTab(pause: Int) async throws {
        try await type("abc\tdef", pause, into: 2, \.password, for: "abcdef")
    }

    /// Types the keys six times, and looks at the field and at the page each time.
    private func type(
        _ keys: String, _ pause: Int, into index: Int, _ text: ReferenceWritableKeyPath<Page, String>, for right: String
    ) async throws {
        let page = Page()
        let window = try HostedWindow(Sample(page: page))
        defer { window.close() }
        try await wait { window.fields.count == 3 }
        let field = window.fields[index]
        field.becomeFirstResponder()
        var wrong: [String] = []

        for _ in 1...6 {
            for key in keys {
                field.insertText(String(key))
                if pause > 0 { try await Task.sleep(for: .milliseconds(pause)) }
            }
            try await Task.sleep(for: .milliseconds(200))
            if field.text != right || page[keyPath: text] != right {
                wrong.append("\(field.text ?? "") on the screen, \(page[keyPath: text]) on the page")
            }

            // The owner of a text can change it, too.
            page[keyPath: text] = ""
            try await wait { field.text == "" }
        }
        #expect(wrong.isEmpty)
    }
}
