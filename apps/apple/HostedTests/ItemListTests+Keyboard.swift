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
        // A window that gets another width must not take the sheet and what is in it away.
        let sheet = try #require(root.presentedViewController)
        for width in [650, 834] as [CGFloat] {
            window.frame.size.width = width
            try await Task.sleep(for: .milliseconds(500))
            #expect(root.presentedViewController === sheet && !sheet.isBeingDismissed, "\(width) wide")
        }
        // Do not tear down the key window in the middle of presenting the confirmation.
        // On iPad the next window can lose its responder while the previous sheet is closing.
        root.dismiss(animated: false)
        try await wait("the confirmation did not close") { root.presentedViewController == nil }
        #expect(list.selection.ids == [items[0].id])
    }

    /// On iPad a focus update can remove the responder just after the list enters edit mode.
    @Test
    func selectionKeysRecoverAnEmptyWindowOnce() async throws {
        defer { close() }
        let host = try HostedWindow(Color.clear)
        defer { host.close() }
        let window = host.window
        try await wait("the window did not become key") { window.isKeyWindow }
        let view = SelectionResponder()
        view.keys = SelectionKeys(trash: nil, end: {})
        window.addSubview(view)
        try #require(view.isFirstResponder)
        try #require(view.resignFirstResponder())
        try await wait("the window lost Escape") { view.isFirstResponder }
        #expect(view.keyCommands?.first?.input == UIKeyCommand.inputEscape)

        try #require(view.resignFirstResponder())
        try await Task.sleep(for: .milliseconds(100))
        #expect(!view.isFirstResponder)
    }

    @Test
    func selectionKeysLeaveFocusWithTheField() async throws {
        defer { close() }
        let host = try HostedWindow(Color.clear)
        defer { host.close() }
        let window = host.window
        try await wait("the window did not become key") { window.isKeyWindow }
        let field = UITextField(frame: CGRect(x: 0, y: 0, width: 200, height: 44))
        window.addSubview(field)
        let view = SelectionResponder()
        view.keys = SelectionKeys(trash: nil, end: {})
        window.addSubview(view)
        try #require(view.isFirstResponder)
        try #require(field.becomeFirstResponder())
        try await Task.sleep(for: .milliseconds(100))
        #expect(field.isFirstResponder)
        #expect(view.keyCommands == nil)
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
