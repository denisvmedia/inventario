import SwiftUI
import Testing
import UIKit

@testable import InventarioApp
@testable import InventarioCore

extension ItemListTests {
    /// Send the command up the real responder chain in a window. Only a visible selection
    /// offers Delete, and its action must reach the same confirmation sheet as the button.
    @Test
    func deleteOnlyAsksForTheVisibleSelection() async throws {
        defer { close() }
        let items = samples(35)
        let list = list(items)
        // Match the iPad's card grid. In a narrow List, UIKit can exit editing on a tab change.
        try await show(list, CGSize(width: 834, height: 1112))
        let window = try #require(around.window)
        func responder() -> SelectionResponder? { window.firstResponder as? SelectionResponder }
        #expect(responder() == nil)
        try await wait("the selection window did not become key") { window.isKeyWindow }
        list.selection.begin(with: items[0].id)
        try await wait("missing selection keys") { responder()?.keys?.trash != nil }
        around.cover = .tab
        try await wait("the old tab still handles Delete") { responder() == nil }
        around.cover = nil
        try await wait("selection keys did not return") { responder() != nil }
        #expect(list.selection.ids == [items[0].id])
        try await wait("the restored selection cannot be deleted") { responder()?.keys?.trash != nil }
        #expect(list.selected.map(\.id) == [items[0].id])
        let commands = try #require(responder()?.keyCommands)
        let delete = try #require(commands.first { $0.input == UIKeyCommand.inputDelete }, "keys: \(commands)")
        #expect(delete.modifierFlags.isEmpty && delete.wantsPriorityOverSystemBehavior)
        #expect(commands.count == 2 && commands.contains { $0.input == UIKeyCommand.inputEscape })
        let action = try #require(delete.action)
        try #require(UIApplication.shared.sendAction(action, to: nil, from: delete, for: nil))
        let root = try #require(window.rootViewController)
        try await wait("no confirmation sheet") {
            root.presentedViewController.map { !$0.isBeingPresented } ?? false
        }
        #expect(list.selection.ids == [items[0].id])
        try await wait("the list kept the keyboard behind its sheet") { responder() == nil }
        // Do not tear down the key window in the middle of presenting the confirmation.
        // On iPad the next window can lose its responder while the previous sheet is closing.
        root.dismiss(animated: false)
        try await wait("the confirmation did not close") { root.presentedViewController == nil }
        #expect(list.selection.ids == [items[0].id])
    }

    @Test
    func escapeClearsTheSelectionWithoutAnAction() async throws {
        defer { close() }
        let items = samples(35)
        let list = list(items)
        try await show(list)
        let window = try #require(around.window)
        func responder() -> SelectionResponder? { window.firstResponder as? SelectionResponder }
        try await wait("the selection window did not become key") { window.isKeyWindow }
        // Use the narrow List and the same animation as Select several. Entering edit
        // mode must not replace the first selected item with the old empty set.
        withAnimation { list.selection.begin(with: items[0].id) }
        try await wait("missing selection keys") { responder()?.keys?.trash != nil }
        try #require(list.selection.ids == [items[0].id])
        let escape = try #require(responder()?.keyCommands?.first { $0.input == UIKeyCommand.inputEscape })
        let cancel = try #require(escape.action)
        try #require(UIApplication.shared.sendAction(cancel, to: nil, from: escape, for: nil))
        try await wait("Escape did not end selection") { !list.selection.isActive && responder() == nil }
        #expect(list.selection.ids.isEmpty)
        #expect(window.rootViewController?.presentedViewController == nil)
    }
}
