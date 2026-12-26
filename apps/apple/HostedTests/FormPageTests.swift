import SwiftUI
import Testing
import UIKit

@testable import InventarioApp
@testable import InventarioCore

/// The form in a window. Only there a field takes keys, a list scrolls to a row that it has not made yet, and the
/// keyboard goes from one field to the next.
@MainActor
@Suite(.serialized, .timeLimit(.minutes(5)))
struct FormPageTests {
    private let subject = ItemForm.Subject.new(UUID())
    private let field = CustomField(
        id: "f1", name: "Length", kind: .number, options: [], templates: [], itemCount: 0, trashedItemCount: 0,
        draftCount: 0
    )

    private func device() async throws -> FormDevice {
        let inventories = StubInventories()
        inventories.change { $0.customFields = .success([field]) }
        return try await FormDevice(inventories)
    }

    /// Holds the model of the page that is in the window.
    private struct Page: View {
        let title: LocalizedStringResource
        let model: FormModel

        var body: some View {
            NavigationStack { FormPage(title: title) { model } }
                .environment(\.scenePhase, .active)
                .dynamicTypeSize(.large)
        }
    }

    private func show(_ model: FormModel) throws -> HostedWindow { try HostedWindow(Page(title: "Form", model: model)) }

    private func holder(in window: HostedWindow) -> FormField? {
        UIApplication.shared.keyboardMarks.first { $0.window === window.window }?.id as? FormField
    }

    /// The field that has the keyboard, which has to be in sight.
    private func seeFocus(_ field: FormField, in window: HostedWindow) async throws {
        try await wait { holder(in: window) == field }
        // The form comes to rest after the last scroll.
        try await Task.sleep(for: .seconds(1))
        let holders = window.inputs.filter(\.isFirstResponder)
        let input = try #require(holders.first)
        let list = try #require(sequence(first: input as UIView, next: \.superview).first { $0 is UICollectionView })
        // What the bars, the keyboard and the row above it leave free.
        let free = list.bounds.inset(by: (list as? UICollectionView)?.adjustedContentInset ?? .zero)
        let place = input.convert(input.bounds, to: list)
        #expect(holder(in: window) == field)
        #expect(free.insetBy(dx: 0, dy: -1).contains(place), "\(field) is at \(place) in \(free)")
    }

    private func pressReturn(in window: HostedWindow) throws {
        try #require(window.focused).insertText("\n")
    }

    @Test
    func aNewItemStartsWithItsName() async throws {
        let model = try await device().open(subject)
        let window = try show(model)
        defer { window.close() }

        try await seeFocus(.name, in: window)
        window.focused?.insertText("Drill")

        try await wait { model.form?.values.name == "Drill" }
    }

    /// A field below the screen has no view yet, and SwiftUI drops a focus for it without a word.
    @Test
    func saveLeadsToAFieldThatIsNotOnTheScreen() async throws {
        let model = try await device().open(subject)
        model.change {
            $0.name = "Drill"
            $0.webLinks = "shop"
        }
        let window = try show(model)
        defer { window.close() }
        try await wait { !window.inputs.isEmpty }
        window.window.frame.size.height = 420

        #expect(model.save() == .webLinks)

        try await seeFocus(.webLinks, in: window)
        #expect(model.view.isMoreOpen)
        #expect(window.inputs.first(where: \.isFirstResponder)?.entered == "shop")
    }

    /// The name is above the screen, and what is wrong with it must not be the only thing in sight.
    @Test
    func saveLeadsBackToTheName() async throws {
        let model = try await device().open(subject)
        let window = try show(model)
        defer { window.close() }
        window.window.frame.size.height = 420
        try await seeFocus(.name, in: window)
        model.goOn(after: .serial)
        try await seeFocus(.notes, in: window)

        #expect(model.save() == .name)

        try await seeFocus(.name, in: window)
    }

    /// Return, and the button above the keyboard for the texts in which Return begins a new line.
    @Test
    func theKeyboardGoesThroughTheWholeForm() async throws {
        let model = try await device().open(subject)
        model.view.isPurchaseOpen = true
        model.view.isMoreOpen = true
        let window = try show(model)
        defer { window.close() }
        window.window.frame.size.height = 420
        try await seeFocus(.name, in: window)
        let order = model.fieldOrder
        #expect(order.count == 14)

        for (field, next) in zip(order, order.dropFirst()) {
            #expect(holder(in: window) == field)
            if window.focused != nil {
                try pressReturn(in: window)
            } else {
                model.goOn(after: field)
            }
            for _ in 0..<80 where holder(in: window) != next { try await Task.sleep(for: .milliseconds(100)) }
            try #require(holder(in: window) == next, "From \(field) the keyboard does not go to \(next)")
        }
        try await seeFocus(.webLinks, in: window)
    }

    /// Each key is on the device, also when several come almost at once and the page goes away right after the last.
    @Test
    func theLastKeyIsKept() async throws {
        let device = try await device()
        let window = try show(device.open(subject))
        try await seeFocus(.name, in: window)
        let input = try #require(window.focused)
        for key in "Cordless drill with two batteries" { input.insertText(String(key)) }
        window.close()

        #expect(device.open(subject).form?.values.name == "Cordless drill with two batteries")
    }

    @Test
    func aLetterInANumberDisappears() async throws {
        let model = try await device().open(subject)
        let window = try show(model)
        defer { window.close() }
        try await seeFocus(.name, in: window)
        try pressReturn(in: window)
        try await wait { holder(in: window) == .quantity }
        let input = try #require(window.focused)
        input.insertText("2")
        input.insertText("x")

        try await wait { input.entered == "12" }
        #expect(model.form?.values.quantity == "12")
    }
}
