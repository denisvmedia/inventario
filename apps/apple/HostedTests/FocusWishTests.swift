import SwiftUI
import Testing
import UIKit

@testable import InventarioApp

/// Runs inside the app, because only a field in a window gets the keyboard. There is one keyboard, so everything that
/// needs it is in this suite.
@MainActor
@Suite(.serialized, .timeLimit(.minutes(5)))
struct FocusWishTests {
    @MainActor
    @Observable
    final class Page {
        var wish: Int? = 1
        /// SwiftUI can learn about a new first responder a frame after UIKit.
        @ObservationIgnored var reported: Int?
        /// The fields that are on the screen. Each one has its number as its text.
        var fields = [1, 2]
        /// How many times the focus goes away again, as it does while a page comes in.
        var losses = 0
        /// A field of the page that goes.
        let old = OldField()
    }

    /// Keeps the keyboard until the page is gone.
    final class OldField: UITextField {
        var isGone = false

        override func resignFirstResponder() -> Bool { isGone && super.resignFirstResponder() }
    }

    private struct OldPage: UIViewRepresentable {
        let field: OldField

        func makeUIView(context: Context) -> OldField { field }
        func updateUIView(_ field: OldField, context: Context) {}
    }

    private struct Sample: View {
        @FocusState private var focus: Int?
        @Namespace private var space
        @Bindable var page: Page

        var body: some View {
            VStack {
                OldPage(field: page.old).frame(height: 44)
                ForEach(page.fields, id: \.self) { id in
                    FieldRow("Field", text: .constant("\(id)"), focus: $focus, id)
                }
            }
            .insists(on: $page.wish, in: space)
            .onChange(of: page.wish, initial: true) {
                if let wish = page.wish { focus = wish }
            }
            .onChange(of: focus) {
                page.reported = focus
                if focus != nil, page.losses > 0 { (focus, page.losses) = (nil, page.losses - 1) }
            }
        }
    }

    private let page = Page()

    /// Shows the page, does something to it, and waits until the wish is gone. Returns the text of the field that has
    /// the keyboard then.
    private func show(meanwhile act: (HostedWindow) async throws -> Void = { _ in }) async throws -> String? {
        let window = try HostedWindow(Sample(page: page))
        defer { window.close() }
        try await act(window)
        try await wait { page.wish == nil }
        return window.focused?.text
    }

    @Test
    func aFieldThatComesLaterGetsTheKeyboard() async throws {
        page.fields = [2]
        let focused = try await show { _ in
            try await Task.sleep(for: .milliseconds(300))
            page.fields = [1, 2]
        }
        #expect(focused == "1")
    }

    @Test
    func aFocusThatGetsLostIsSetAgain() async throws {
        page.losses = 2
        #expect(try await show() == "1")
        #expect(page.losses == 0)
    }

    @Test
    func theFieldThatThePersonChoosesKeepsTheKeyboard() async throws {
        let focused = try await show { window in
            // UIKit can move first. Let SwiftUI finish applying the original focus
            // before simulating a tap on a different field.
            try await wait { page.reported == 1 && window.focused?.text == "1" }
            // A tap does the same.
            #expect(window.fields.first { $0.text == "2" }?.becomeFirstResponder() == true)
        }
        #expect(focused == "2")
    }

    /// The person presses Return again as soon as the next field has the keyboard.
    @Test
    func theNextWishTakesTheKeyboardFromTheOneBefore() async throws {
        page.fields = Array(1...8)
        let focused = try await show { window in
            for field in 2...8 {
                // A synthetic Return as soon as UIKit moves the keyboard can update the same
                // SwiftUI frame twice. Require both views of the current field before advancing.
                let current = field - 1
                let deadline = ContinuousClock.now + .seconds(15)
                try await wait {
                    ContinuousClock.now >= deadline ||
                        (page.reported == current && window.focused?.text == "\(current)")
                }
                try #require(page.reported == current)
                try #require(window.focused?.text == "\(current)")
                page.wish = field
                window.focused?.resignFirstResponder()
            }
        }
        #expect(focused == "8")
    }

    /// A list in a sheet has the field that has the keyboard some dozens of views deep.
    @Test
    func aLookAtTheKeyboardIsQuickAlsoInADeepPage() throws {
        let window = try HostedWindow(Color.clear)
        defer { window.close() }
        var place: UIView = window.window
        for _ in 0..<60 {
            let view = UIView()
            place.addSubview(view)
            place = view
        }
        let field = UITextField()
        place.addSubview(field)
        #expect(field.becomeFirstResponder())

        let time = ContinuousClock().measure { _ = UIApplication.shared.keyboardMarks }

        #expect(time < .seconds(1))
    }

    @Test
    func aFieldOfThePageThatGoesDoesNotCount() async throws {
        page.wish = nil
        let focused = try await show { window in
            try await wait { page.old.becomeFirstResponder() }
            page.wish = 1
            // Some looks at the window.
            try await Task.sleep(for: .milliseconds(700))
            #expect(window.focused === page.old)
            #expect(!UIApplication.shared.keyboardMarks.contains { $0.id == AnyHashable(1) })
            #expect(page.wish == 1)
            page.old.isGone = true
        }
        #expect(focused == "1")
    }
}
