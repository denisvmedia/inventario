import InventarioCore
import SwiftUI

/// How the items of a list are laid out in the room that they have.
nonisolated struct ListForm: Hashable {
    enum Kind {
        case rows, cards, tiles
    }

    let kind: Kind
    /// How many items are next to each other.
    let columns: Int
    /// Whether an item stands next to the list.
    let isNarrowed: Bool
    /// About how much the list moves from one line of items to the next one.
    let step: CGFloat
}

/// What is in sight in one form of a list. No view reads it while the list scrolls, so nothing changes in each frame.
final class ListSight {
    let form: ListForm?
    /// The items of which at least a part is in sight.
    var items: Set<ListedItem.ID> = []
    /// The height of what is above the items and moves with them.
    var head: CGFloat = 0
    /// How far the list has moved past the start of its items. A scroll position counts from there, too.
    var offset: CGFloat = 0
    /// The item that the finger was on last, and its distance from the top of the list.
    var pressed: (item: ListedItem.ID, distance: CGFloat)?

    init(_ form: ListForm? = nil) {
        self.form = form
    }
}

/// Keeps the place in a list when its form changes: from rows to tiles, or when an item opens next to it.
final class ListPlace {
    /// Where a new form begins.
    enum Beginning: Equatable {
        case top
        /// This item is the first one in sight.
        case item(ListedItem.ID)
        /// Exactly here, for a form that was there before.
        case offset(CGFloat)
    }

    /// A copy of a sight, because the items of a form leave its sight when the form goes away.
    private struct Left {
        let form: ListForm
        let items: Set<ListedItem.ID>
        let offset: CGFloat
    }

    /// The form that is on the screen.
    private(set) var sight = ListSight()
    /// The list as it was before an item opened next to it.
    private var left: Left?
    /// The item that the narrow list began with. When the item closes, nobody names it any more.
    private var beside: ListedItem.ID?
    /// An item of an earlier start of the app. It has to come into sight when the rows are there.
    var awaited: ListedItem.ID?

    /// A form is on the screen now.
    func settle(_ next: ListSight) {
        guard next !== sight else { return }
        if next.form?.isNarrowed == true, let form = sight.form, !form.isNarrowed {
            left = Left(form: form, items: sight.items, offset: sight.offset)
        }
        if next.form?.isNarrowed == false { left = nil }
        sight = next
    }

    /// The first of `rows` that is in sight. Nil at the top of the list.
    func first(of rows: [ListedItem]) -> ListedItem.ID? {
        awaited ?? rows.first { sight.items.contains($0.id) }.flatMap { $0.id == rows.first?.id ? nil : $0.id }
    }

    /// Where a new form begins. An opened item stays about where it is on the screen, and the wide list comes back to
    /// where it was. Without an item the first one in sight stays the first.
    func beginning(of form: ListForm, in rows: [ListedItem], opened: ListedItem.ID?) -> Beginning {
        if let awaited, rows.contains(where: { $0.id == awaited }) { return .item(awaited) }
        if form.isNarrowed { beside = opened }
        let item = opened ?? (sight.form?.isNarrowed == true ? sight.pressed?.item ?? beside : nil)
        if !form.isNarrowed, let left, left.form == form, let item, left.items.contains(item) {
            return .offset(left.offset)
        }
        guard let index = index(of: item, in: rows) else { return .top }
        return index == 0 ? .top : .item(rows[index].id)

        func index(of item: ListedItem.ID?, in rows: [ListedItem]) -> Int? {
            if let item, sight.items.contains(item), let index = rows.firstIndex(where: { $0.id == item }) {
                let distance = sight.pressed.flatMap { $0.item == item ? $0.distance : nil } ?? 0
                let first = index - form.columns * Int(max(distance, 0) / form.step)
                // Close to the start of the list, its first line and what is above it stay in sight.
                return first <= form.columns ? 0 : first
            }
            return rows.firstIndex { sight.items.contains($0.id) }
        }
    }
}
