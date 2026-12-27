import SwiftUI

/// Pages side by side over the whole window. A swipe leads to the next one. Only the page in sight and its neighbors
/// exist.
///
/// It is made of UIKit, because each page has a scroll view or a gesture of its own. This one tells for sure when a
/// page has come to rest, and it does not turn while a photo is enlarged.
struct Pager<Page: View>: UIViewControllerRepresentable {
    let count: Int
    /// The page to show. It changes when the person chooses one from the strip.
    let current: Int
    let canTurn: Bool
    /// A page is in the middle of the window now, while the finger can still be down.
    let onTurn: (Int) -> Void
    /// A page has come to rest.
    let onRest: (Int) -> Void
    @ViewBuilder let page: (Int) -> Page

    func makeUIViewController(context: Context) -> PagerController {
        PagerController(count: count, start: current) { index in
            let host = UIHostingController(rootView: page(index))
            host.view.backgroundColor = .clear
            host.safeAreaRegions = []
            return host
        }
    }

    func updateUIViewController(_ pager: PagerController, context: Context) {
        (pager.onTurn, pager.onRest) = (onTurn, onRest)
        pager.canTurn = canTurn
        pager.go(to: current)
    }
}

final class PagerController: UIViewController {
    /// The black between two pages.
    static let gap: CGFloat = 16

    var onTurn: (Int) -> Void = { _ in }
    var onRest: (Int) -> Void = { _ in }
    var canTurn = true {
        didSet { scroll.isScrollEnabled = canTurn }
    }
    private(set) var current: Int
    private(set) var pages: [Int: UIViewController] = [:]
    let scroll = UIScrollView()
    private let count: Int
    private let makePage: (Int) -> UIViewController
    private var resting: Int
    /// The size changes, and the scroll view moves although nobody turns a page.
    private var isArranging = false

    init(count: Int, start: Int, makePage: @escaping (Int) -> UIViewController) {
        self.count = count
        self.makePage = makePage
        (current, resting) = (start, start)
        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("There is no storyboard") }

    override func viewDidLoad() {
        super.viewDidLoad()
        scroll.isPagingEnabled = true
        scroll.showsHorizontalScrollIndicator = false
        scroll.showsVerticalScrollIndicator = false
        scroll.contentInsetAdjustmentBehavior = .never
        // Two fingers enlarge a photo, also when they first move to the side.
        scroll.panGestureRecognizer.maximumNumberOfTouches = 1
        scroll.delegate = self
        view.addSubview(scroll)
        loadPages()
    }

    // MARK: - Pages

    /// Shows another page at once. The one who asks for it knows about it, so this tells nobody.
    func go(to index: Int) {
        guard index != current, (0..<count).contains(index) else { return }
        (current, resting) = (index, index)
        guard isViewLoaded else { return }
        isArranging = true
        scroll.setContentOffset(CGPoint(x: CGFloat(index) * width, y: 0), animated: false)
        isArranging = false
        loadPages()
    }

    private func loadPages() {
        let near = max(current - 1, 0)...min(current + 1, count - 1)
        for (index, page) in pages where !near.contains(index) {
            page.willMove(toParent: nil)
            page.view.removeFromSuperview()
            page.removeFromParent()
            pages[index] = nil
        }
        for index in near {
            let page = pages[index] ?? add(makePage(index), at: index)
            // VoiceOver would read the page beside this one, too.
            page.view.accessibilityElementsHidden = index != current
        }
    }

    private func add(_ page: UIViewController, at index: Int) -> UIViewController {
        pages[index] = page
        addChild(page)
        scroll.addSubview(page.view)
        page.didMove(toParent: self)
        page.view.frame = frame(of: index)
        return page
    }

    // MARK: - Layout

    /// A page and its gap.
    private var width: CGFloat { scroll.bounds.width }

    private func frame(of index: Int) -> CGRect {
        let left = CGFloat(index) * width + Self.gap / 2
        return CGRect(x: left, y: 0, width: max(width - Self.gap, 0), height: scroll.bounds.height)
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        let place = view.bounds.insetBy(dx: -Self.gap / 2, dy: 0)
        guard scroll.frame != place, view.bounds.width > 0 else { return }
        isArranging = true
        scroll.frame = place
        scroll.contentSize = CGSize(width: CGFloat(count) * width, height: place.height)
        scroll.contentOffset = CGPoint(x: CGFloat(current) * width, y: 0)
        for (index, page) in pages { page.view.frame = frame(of: index) }
        isArranging = false
        // The device can turn while the page still moves, and that ends the movement.
        rest()
    }
}

extension PagerController: UIScrollViewDelegate {
    func scrollViewDidScroll(_ scrollView: UIScrollView) {
        guard !isArranging, width > 0 else { return }
        let index = min(max(Int((scroll.contentOffset.x / width).rounded()), 0), count - 1)
        guard index != current else { return }
        current = index
        loadPages()
        onTurn(index)
    }

    func scrollViewDidEndDecelerating(_ scrollView: UIScrollView) { rest() }

    func scrollViewDidEndDragging(_ scrollView: UIScrollView, willDecelerate decelerate: Bool) {
        if !decelerate { rest() }
    }

    private func rest() {
        guard resting != current else { return }
        resting = current
        onRest(current)
    }
}
