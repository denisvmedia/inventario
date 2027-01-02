import SwiftUI

/// Brings an item of a `List` to the top of it.
///
/// The list of iOS 26 ends the app when it has to scroll to a row that it does not have yet, or no longer has. The rows
/// and the scroll both wait for the next frame, and something can change until then. So the views first get the rows of
/// this moment, and then carry out the scroll. They cannot do that during a change of the list, so it is in a task.
@Observable
final class RowScroll {
    /// The list is not to be seen until it is at its place.
    fileprivate private(set) var isUnderWay = false
    @ObservationIgnored fileprivate weak var finder: UIView?

    /// `isThere` tells whether the list has the item at that moment.
    func show(_ item: String, in reader: ScrollViewProxy, isThere: @escaping () -> Bool) {
        isUnderWay = true
        Task {
            defer { isUnderWay = false }
            root?.layoutIfNeeded()
            guard isThere() else { return }
            reader.scrollTo(item, anchor: .top)
            root?.layoutIfNeeded()
        }
    }

    /// The number of the first item below the bar, 0 also while something above the items is there. It only looks at
    /// the cells on the screen, because the list must not lay itself out while SwiftUI draws.
    var firstRow: Int? {
        guard let list else { return nil }
        let top = list.contentOffset.y + list.adjustedContentInset.top
        let first = list.visibleCells
            .filter { $0.frame.maxY - top > 0.3 * $0.frame.height }
            .min { $0.frame.minY < $1.frame.minY }
        guard let path = first.flatMap(list.indexPath) else { return nil }
        // Each group of rows is a section.
        return path.section == 0 ? 0 : (1..<path.section).reduce(path.item) { $0 + list.numberOfItems(inSection: $1) }
    }

    /// The view of the `List`. It is the one that is closest to the finder.
    private var list: UICollectionView? {
        func search(_ view: UIView) -> UICollectionView? {
            view as? UICollectionView ?? view.subviews.lazy.compactMap(search).first
        }
        var place = finder?.superview
        while let view = place {
            if let list = search(view) { return list }
            place = view.superview
        }
        return nil
    }

    /// The window, or the top view of a page that is not in it yet.
    private var root: UIView? {
        var view = finder
        while let next = view?.superview { view = next }
        return view
    }
}

/// Belongs around the list that a `RowScroll` moves.
struct RowScrollPlace: ViewModifier {
    let scroll: RowScroll

    func body(content: Content) -> some View {
        content
            // It appears at once, also in a window that changes with an animation.
            .animation(nil) { $0.opacity(scroll.isUnderWay ? 0 : 1) }
            .background { Finder(scroll: scroll) }
    }

    /// An empty view that knows where it is.
    private struct Finder: UIViewRepresentable {
        let scroll: RowScroll

        func makeUIView(context: Context) -> UIView {
            let view = UIView()
            view.isUserInteractionEnabled = false
            return view
        }

        func updateUIView(_ view: UIView, context: Context) { scroll.finder = view }
    }
}
