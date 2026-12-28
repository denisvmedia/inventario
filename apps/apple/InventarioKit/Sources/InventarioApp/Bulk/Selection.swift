import SwiftUI

/// The rows of a list that a person has selected, to change them together. A row is known by its ID.
@Observable
final class Selection {
    private(set) var isActive: Bool
    private(set) var ids: Set<String>

    /// `ids` are the rows that were selected before the app has left the memory.
    init(_ ids: Set<String> = []) {
        self.ids = ids
        isActive = !ids.isEmpty
    }

    /// Nil while nobody selects anything.
    func mark(of id: String) -> Bool? { isActive ? ids.contains(id) : nil }

    func begin(with id: String? = nil) {
        isActive = true
        if let id { ids.insert(id) }
    }

    func toggle(_ id: String) {
        if ids.remove(id) == nil { ids.insert(id) }
    }

    func choose(_ ids: Set<String>) {
        if ids != self.ids { self.ids = ids }
    }

    /// An action must not change a row that is out of sight, so a list calls this when it has other rows.
    func keep(only rows: Set<String>) { choose(ids.intersection(rows)) }

    func end() {
        isActive = false
        choose([])
    }
}

extension Selection {
    /// The selection as a `List` has it. The system also begins one, with two fingers that move over the rows. It can
    /// select the first rows before it changes the mode.
    var ofList: Binding<Set<String>> {
        Binding {
            self.ids
        } set: { ids in
            if !ids.isEmpty { self.begin() }
            self.choose(ids)
        }
    }

    var editMode: Binding<EditMode> {
        Binding {
            self.isActive ? .active : .inactive
        } set: { mode in
            if mode.isEditing { self.begin() } else { self.end() }
        }
    }
}

/// Says on a picture whether it is selected.
struct SelectionMark: View {
    let isSelected: Bool

    var body: some View {
        Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
            .font(.system(size: 24))
            .symbolRenderingMode(.palette)
            .foregroundStyle(isSelected ? Color.brandOnAccent : .white, Color.accentColor)
            .background { if !isSelected { Circle().fill(.black.opacity(0.25)) } }
            .shadow(color: .black.opacity(0.3), radius: 2)
            .accessibilityHidden(true)
    }
}
