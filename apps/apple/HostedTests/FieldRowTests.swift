import SwiftUI
import Testing

@testable import InventarioApp

/// Runs inside the app, because only there a text field takes keys.
@MainActor
struct FieldRowTests {
    /// Measure just the caption. The text field below it can grow independently.
    @Test
    func formCaptionsFollowTheTextSize() {
        for caption: LocalizedStringResource in [.Form.brand, .Form.model, .Item.notes, .Item.quantityLabel] {
            checkGrowth(NamedRow(name: caption, hint: nil) {
            } field: {
                Color.clear.frame(height: 0)
            })
        }
        checkGrowth(PickLabel(name: "Item type", value: "Other", symbol: "shippingbox"))
    }

    @Test
    func theOrganizeHeadingFollowsTheTextSize() {
        checkGrowth(SectionName(.Settings.organize))
    }

    private func checkGrowth(_ view: some View) {
        func height(_ size: DynamicTypeSize) -> CGFloat {
            let host = UIHostingController(rootView: view.environment(\.dynamicTypeSize, size))
            return host.sizeThatFits(in: CGSize(width: 300, height: 1000)).height
        }
        var previous = height(.large)
        for size in DynamicTypeSize.allCases where size > .large {
            let current = height(size)
            #expect(current > previous, "Caption at \(size)")
            previous = current
        }
        #expect(previous > 2 * height(.large))
    }

    @Observable
    final class Page {
        /// Takes digits only, as the page for a code does.
        var code = "" {
            didSet { if code.contains(where: { !$0.isNumber }) { code.removeAll { !$0.isNumber } } }
        }
        var name = ""
        var password = ""
        /// Has a longest text, as a message to the people of a server does.
        var message = "" {
            didSet { if message.count > 8 { message = String(message.prefix(8)) } }
        }
    }

    private struct Sample: View {
        @Bindable var page: Page
        @FocusState private var focus: Int?

        var body: some View {
            Form {
                FieldRow("Code", text: $page.code, focus: $focus, 1)
                FieldRow("Name", text: $page.name, focus: $focus, 2)
                PasswordRow($page.password, focus: $focus, 3)
                LongFieldRow("Message", text: $page.message, focus: $focus, 4)
            }
        }
    }

    /// The pauses between two keys, in milliseconds. A busy app gets several keys almost at once.
    nonisolated private static let pauses = [0, 1, 4]

    @Test(.timeLimit(.minutes(5)), arguments: ["12345678", "1a2bc34d"], pauses)
    func aCodeHasEachDigit(keys: String, pause: Int) async throws {
        try await type(keys, pause, into: 0, \.code, for: keys.filter(\.isNumber))
    }

    /// In the second text, the key after the tab is deleted again.
    nonisolated private static let withTab = ["abc\tdef", "abc\tx\(delete)def"]
    nonisolated private static let delete: Character = "\u{8}"

    @Test(.timeLimit(.minutes(5)), arguments: withTab, pauses)
    func aNameHasEachLetterButNoTab(keys: String, pause: Int) async throws {
        try await type(keys, pause, into: 1, \.name, for: "abcdef")
    }

    @Test(.timeLimit(.minutes(5)), arguments: withTab, pauses)
    func aPasswordHasEachLetterButNoTab(keys: String, pause: Int) async throws {
        try await type(keys, pause, into: 2, \.password, for: "abcdef")
    }

    @Test(
        .timeLimit(.minutes(5)),
        arguments: [("ab\ncd\tef", "ab\ncdef"), ("ab\n\ncdefghij", "ab\n\ncdef")], pauses
    )
    func aLongTextHasEachLetterAndLineButNoTab(keys: (typed: String, left: String), pause: Int) async throws {
        try await type(keys.typed, pause, into: 3, \.message, for: keys.left)
    }

    /// Types the keys six times, and looks at the field and at the page each time. A key that is lost does not come
    /// back, so it does no harm to wait for the right text.
    private func type(
        _ keys: String, _ pause: Int, into index: Int, _ text: ReferenceWritableKeyPath<Page, String>, for right: String
    ) async throws {
        let page = Page()
        let window = try HostedWindow(Sample(page: page))
        defer { window.close() }
        try await wait { window.inputs.count == 4 }
        let field = window.inputs[index]
        field.becomeFirstResponder()
        var wrong: [String] = []

        for _ in 1...6 {
            for key in keys {
                if key == Self.delete { field.deleteBackward() } else { field.insertText(String(key)) }
                if pause > 0 { try await Task.sleep(for: .milliseconds(pause)) }
            }
            let end = ContinuousClock.now + .seconds(5)
            while field.entered != right || page[keyPath: text] != right, ContinuousClock.now < end {
                try await Task.sleep(for: .milliseconds(10))
            }
            try await Task.sleep(for: .milliseconds(100))
            if field.entered != right || page[keyPath: text] != right {
                wrong.append("\(field.entered) on the screen, \(page[keyPath: text]) on the page")
            }

            // The owner of a text can change it, too.
            page[keyPath: text] = ""
            try await wait { field.entered.isEmpty }
        }
        #expect(wrong.isEmpty)
    }
}
