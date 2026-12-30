import SwiftUI

/// A command belongs to the view that publishes it, just as a tap on its button does.
struct KeyboardAction {
    let perform: () -> Void
}

extension FocusedValues {
    @Entry var inventoryHome: Home?
    @Entry var searchList: KeyboardAction?
    @Entry var itemArea: String?
    @Entry var openRow: KeyboardAction?
    @Entry var trashSelection: KeyboardAction?
}

/// The menu bar and the same actions from a hardware keyboard. A sheet and the lock have their own controls.
public struct InventoryCommands: Commands {
    @FocusedValue(\.inventoryHome) private var home
    @FocusedValue(\.searchList) private var search
    @FocusedValue(\.itemArea) private var area
    @FocusedValue(\.openRow) private var open
    @FocusedValue(\.trashSelection) private var trash

    public init() {}

    public var body: some Commands {
        CommandGroup(replacing: .newItem) {
            Button(.Form.newItem) {
                guard let navigator = home?.navigator, home?.workspace?.canWrite == true else { return }
                navigator.open(.newItem(NewItem(area: area)), after: .root(navigator.tab))
            }
            .keyboardShortcut("n")
            .disabled(home?.workspace?.canWrite != true)
            if let open, home != nil {
                Button(.Items.openItem, action: open.perform).keyboardShortcut(.return, modifiers: [])
            }
        }
        CommandGroup(after: .pasteboard) {
            Button(.Shell.find) { search?.perform() }
                .keyboardShortcut("f")
                .disabled(home == nil || search == nil)
            if let trash, home != nil {
                Button(.Items.moveToTrash, action: trash.perform).keyboardShortcut(.delete, modifiers: [])
            }
        }
        CommandGroup(after: .toolbar) {
            Button(.Shell.reload) { home?.workspace?.reload() }
                .keyboardShortcut("r")
                .disabled(home == nil)
        }
        // iPadOS otherwise handles Command-comma by leaving Inventario for the Settings app.
        CommandGroup(replacing: .appSettings) {
            Button(.Shell.settings) { withAnimation { home?.openSettings() } }
                .keyboardShortcut(",")
                .disabled(home == nil)
        }
        CommandMenu(String(localized: .Shell.go)) {
            ForEach(AppTab.allCases) { tab in
                Button(tab.title) { home?.navigator?.choose(tab) }
                    .keyboardShortcut(tab.shortcut)
                    .disabled(home == nil)
            }
        }
    }
}

extension AppTab {
    var shortcut: KeyEquivalent {
        switch self {
        case .items: "1"
        case .places: "2"
        case .activity: "3"
        case .files: "4"
        case .inbox: "5"
        }
    }
}

extension View {
    /// Let the system move focus by the actual positions of the rows and tiles, including after a resize. Only
    /// the row with focus offers Return. A field in the same window keeps its own Return and arrow keys.
    @ViewBuilder func keyboardRow(open: @escaping () -> Void) -> some View {
        // Every caller is a Button. On iPadOS 26 a second focus target can outlive
        // the List when rotation switches to cards. UIKit then asks the removed
        // row for its frame while detaching the refresh control.
        let row = hoverEffect(.highlight)
        if #available(iOS 27, *) {
            row.focusable().modifier(RowCommand(open: open))
        } else {
            row.focusedValue(\.openRow, KeyboardAction(perform: open))
        }
    }
}

/// Publishing a new Return action for every card while a grid opens can keep iOS 27
/// updating focus during layout. Only the focused button needs to supply an action.
private struct RowCommand: ViewModifier {
    @FocusState private var isFocused: Bool
    let open: () -> Void

    func body(content: Content) -> some View {
        content
            .focused($isFocused)
            .focusedValue(\.openRow, isFocused ? KeyboardAction(perform: open) : nil)
    }
}
