import InventarioCore
import SwiftUI

/// How the items of a list are laid out in the room that they have. An item is a row of any list here, and `String` is
/// its ID.
nonisolated struct ListForm: Hashable {
    enum Kind {
        case rows, cards, tiles
    }

    let kind: Kind
    /// How many items are next to each other.
    let columns: Int
    /// Whether an item stands next to the list.
    let isNarrowed: Bool
    /// About how much the list moves from one line of items to the next one. It changes with each point of width.
    let step: CGFloat

    /// While this stays the same, a list keeps its views and only gives them another size.
    var arrangement: Arrangement { Arrangement(kind: kind, columns: columns, isNarrowed: isNarrowed) }

    struct Arrangement: Hashable {
        let kind: Kind
        let columns: Int
        let isNarrowed: Bool
    }
}

/// What is in sight in one form of a list. No view reads it while the list scrolls, so nothing changes in each frame.
final class ListSight {
    var form: ListForm?
    /// The items of which at least a part is in sight at this moment.
    private var current: Set<String> = []
    /// The items that the list takes its place from. They follow the ones in sight at the end of each turn of the run
    /// loop, so a width that has just changed does not count yet. When all leave at once, because another page or tab
    /// covers the list or because it gets another form, they stay here, and the list still knows its place.
    private(set) var items: Set<String> = []
    private var isCounting = false
    /// The marks of the cells belong to one round. A new round has new marks, and each of them reports.
    let round = Round()
    private var nextRound: Task<Void, Never>?
    /// The item that the list is moving to. Until it is in sight, nothing else counts.
    var target: String? { didSet { count() } }
    /// Finds the first row below the bar. Only the `List` of iOS 26 needs it. There, `onScrollVisibilityChange` counts
    /// a row under the bar as in sight.
    var firstRow: (() -> Int?)?
    /// The height of what is above the items and moves with them.
    var head: CGFloat = 0
    /// How far the list has moved past the start of its items. A scroll position counts from there, too.
    var offset: CGFloat = 0
    /// The item that the finger was on last, and its distance from the top of the list.
    var pressed: (item: String, distance: CGFloat)?

    init(_ form: ListForm? = nil) {
        self.form = form
    }

    /// The items in sight, or the last ones while something covers the list.
    var shown: Set<String> { current.isEmpty ? items : current }

    func enter(_ item: String) {
        current.insert(item)
        count()
    }

    func leave(_ item: String) {
        if current.remove(item) != nil { count() }
    }

    /// SwiftUI leaves out reports when it lays out a list several times in one frame, as for a window that turns, and
    /// it does not catch up on them. So all items in sight report again when the list is at rest.
    func askAgain() {
        nextRound?.cancel()
        nextRound = Task {
            guard (try? await Task.sleep(for: .milliseconds(100))) != nil else { return }
            current = []
            round.number += 1
        }
    }

    @Observable
    final class Round {
        fileprivate(set) var number = 0
    }

    private func count() {
        guard !isCounting else { return }
        isCounting = true
        Task {
            isCounting = false
            guard !current.isEmpty else { return }
            if let target {
                guard current.contains(target) else { return }
                self.target = nil
            }
            items = current
        }
    }
}

/// Keeps the place in a list when its form changes: from rows to tiles, or when an item opens next to it.
final class ListPlace {
    /// Where a new form begins.
    enum Beginning: Equatable {
        case top
        /// This item is the first one in sight.
        case item(String)
        /// Exactly here, for a form that was there before. This item was its first one in sight.
        case offset(CGFloat, first: String?)
    }

    /// The form that is on the screen.
    private(set) var sight = ListSight()
    /// The list as it was before an item opened next to it.
    private var left: ListSight?
    /// The item that the narrow list began with. When the item closes, nobody names it any more.
    private var beside: String?
    /// An item of an earlier start of the app. It has to come into sight when the rows are there.
    var awaited: String?
    /// The item that the list was moved to. It counts as the first one until the person scrolls, so a list that changes
    /// its form or its width again and again does not move a bit further each time.
    private(set) var held: String?
    /// The first item of a list that came back to its offset. It counts until the new form knows what is in sight.
    private var former: String?

    /// A form is on the screen now, and it has begun there.
    func settle(_ next: ListSight, at beginning: Beginning) {
        guard next !== sight else { return }
        if next.form?.isNarrowed == true, sight.form?.isNarrowed == false { left = sight }
        if next.form?.isNarrowed == false { left = nil }
        sight = next
        switch beginning {
        case .top: (former, held) = (nil, nil)
        case .item(let item): (former, held) = (nil, item)
        case .offset(_, let first): (former, held) = (first, nil)
        }
        hold(held)
    }

    /// The first of `rows` that is in sight. Nil at the top of the list.
    func first(of rows: [some Identifiable<String>]) -> String? {
        if let awaited { return awaited }
        guard let index = firstIndex(in: rows), index > 0 else { return nil }
        return rows[index].id
    }

    /// The first of `rows` that is in sight, and the list has to stay there.
    func hold(in rows: [some Identifiable<String>]) -> String? {
        hold(firstIndex(in: rows).flatMap { $0 == 0 ? nil : rows[$0].id })
        return held
    }

    /// The list moves to this item. Without one, for example when the person scrolls, it is free.
    func hold(_ item: String?) {
        held = item
        sight.target = item
    }

    private func firstIndex(in rows: [some Identifiable<String>]) -> Int? {
        let stays = held.map { sight.target == $0 || sight.items.contains($0) } ?? false
        if stays, let index = rows.firstIndex(where: { $0.id == held }) { return index }
        if let row = sight.firstRow?(), rows.indices.contains(row) { return row }
        return rows.firstIndex { sight.items.isEmpty ? $0.id == former : sight.items.contains($0.id) }
    }

    /// Where a new form begins. An opened item stays about where it is on the screen, and the wide list comes back to
    /// where it was. Without an item the first one in sight stays the first.
    func beginning(of form: ListForm, in rows: [some Identifiable<String>], opened: String?) -> Beginning {
        if let awaited, rows.contains(where: { $0.id == awaited }) { return .item(awaited) }
        if form.isNarrowed { beside = opened }
        let item = opened ?? (sight.form?.isNarrowed == true ? sight.pressed?.item ?? beside : nil)
        if !form.isNarrowed, let left, left.form == form, let item, left.items.contains(item) {
            return .offset(left.offset, first: rows.first { left.items.contains($0.id) }?.id)
        }
        guard let index = index(of: item, in: rows) else { return .top }
        return index == 0 ? .top : .item(rows[index].id)

        func index(of item: String?, in rows: [some Identifiable<String>]) -> Int? {
            if let item, sight.items.contains(item), let index = rows.firstIndex(where: { $0.id == item }) {
                let distance = sight.pressed.flatMap { $0.item == item ? $0.distance : nil } ?? 0
                let first = index - form.columns * Int(max(distance, 0) / form.step)
                // Close to the start of the list, its first line and what is above it stay in sight.
                return first <= form.columns ? 0 : first
            }
            return firstIndex(in: rows)
        }
    }
}
