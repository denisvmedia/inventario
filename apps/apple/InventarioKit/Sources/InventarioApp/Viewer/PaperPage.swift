import PDFKit
import SwiftUI

/// A PDF from top to bottom, with the number of the page in sight.
struct PaperPage: View {
    @State private var number = 1
    let document: PDFDocument
    let title: String
    let covered: EdgeInsets
    var previewID: String?

    // Name the generated preview as one image. Leave PDFKit's reading order
    // intact for attached files and keep the page counter separate in both.
    @ViewBuilder private var pages: some View {
        let paper = Paper(document: document, covered: covered) { number = $0 }
        if let previewID {
            paper
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(Text(verbatim: title))
                .accessibilityAddTraits(.isImage)
                .accessibilityIdentifier(previewID)
        } else {
            paper
        }
    }

    var body: some View {
        pages
            .overlay(alignment: .bottomTrailing) {
                if document.pageCount > 1 {
                    Text(verbatim: "\(number) / \(document.pageCount)")
                        .font(.footnote.weight(.semibold))
                        .monospacedDigit()
                        .dynamicTypeSize(...DynamicTypeSize.accessibility1)
                        .foregroundStyle(.white)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background(.black.opacity(0.65), in: .capsule)
                        .padding(12)
                        .padding(covered)
                        .allowsHitTesting(false)
                        .accessibilityLabel(Text(.Viewer.pageNumber(number)))
                        .accessibilityIdentifier("page-number")
                }
            }
    }
}

private struct Paper: UIViewRepresentable {
    let document: PDFDocument
    let covered: EdgeInsets
    let onPage: (Int) -> Void

    func makeUIView(context: Context) -> PaperView { PaperView(document) }

    func updateUIView(_ view: PaperView, context: Context) {
        view.onPage = onPage
        view.covered = UIEdgeInsets(
            top: covered.top, left: covered.leading, bottom: covered.bottom, right: covered.trailing
        )
    }
}

/// Shows a document with PDFKit, which draws each part again as large as it gets, so its text stays sharp.
///
/// The zoom with two taps is that of the app, and the place in sight stays when the window changes its shape. PDFKit
/// forgets it.
final class PaperView: UIView {
    /// How much larger a page can get than it is when its width is on the screen.
    static let most: CGFloat = 4
    static let doubleTapped: CGFloat = 2.2
    /// On a wide window a line would get too long, and the letters too large.
    private static let widest: CGFloat = 900

    var onPage: (Int) -> Void = { _ in }
    /// What the bars cover. The document goes on below them.
    var covered = UIEdgeInsets.zero {
        didSet { if covered != oldValue { setNeedsLayout() } }
    }
    let pdf = PDFView()
    /// The size and the insets that the document is laid out for.
    private var laidOut: (size: CGSize, covered: UIEdgeInsets)?

    init(_ document: PDFDocument) {
        super.init(frame: .zero)
        pdf.displayMode = .singlePageContinuous
        pdf.displayDirection = .vertical
        pdf.backgroundColor = .clear
        pdf.document = document
        pdf.accessibilityIdentifier = "pdf"
        addSubview(pdf)
        scroll?.contentInsetAdjustmentBehavior = .never
        let twice = UITapGestureRecognizer(target: self, action: #selector(tappedTwice))
        twice.numberOfTapsRequired = 2
        twice.delegate = self
        pdf.addGestureRecognizer(twice)
        NotificationCenter.default.addObserver(
            self, selector: #selector(pageChanged), name: .PDFViewPageChanged, object: pdf
        )
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("There is no storyboard") }

    /// The view inside `PDFView` that moves.
    var scroll: UIScrollView? {
        var views = pdf.subviews
        while let view = views.popLast() {
            if let scroll = view as? UIScrollView { return scroll }
            views += view.subviews
        }
        return nil
    }

    // MARK: - The place in the document

    override func layoutSubviews() {
        super.layoutSubviews()
        guard bounds.width > 0, bounds.height > 0, laidOut.map({ $0 != (bounds.size, covered) }) ?? true else { return }
        // The title can finish measuring after the first page appears. Keep its
        // top edge below the bar, but preserve the reading position farther down.
        let atTop = scroll.map { $0.contentOffset.y <= -$0.adjustedContentInset.top + 1 } ?? false
        let place = laidOut == nil ? nil : placeInSight
        let zoom = laidOut == nil ? 1 : pdf.scaleFactor / pdf.minScaleFactor
        pdf.frame = bounds
        pdf.layoutIfNeeded()
        laidOut = (bounds.size, covered)
        let free = min(bounds.width - covered.left - covered.right, Self.widest)
        let fit = pdf.scaleFactorForSizeToFit * free / bounds.width
        guard fit > 0, fit.isFinite else { return }
        pdf.minScaleFactor = fit
        pdf.maxScaleFactor = fit * Self.most
        pdf.scaleFactor = fit * zoom
        scroll?.contentInset = covered
        scroll?.verticalScrollIndicatorInsets = covered
        pdf.layoutIfNeeded()
        if let place { show(place) }
        if place == nil || atTop { scroll?.contentOffset.y = -covered.top }
    }

    private struct Place {
        let page: PDFPage
        let point: CGPoint
    }

    private var middle: CGPoint { CGPoint(x: pdf.bounds.midX, y: pdf.bounds.midY) }

    /// The part of a page that is in the middle.
    private var placeInSight: Place? { place(at: middle) }

    private func place(at point: CGPoint) -> Place? {
        pdf.page(for: point, nearest: true).map { Place(page: $0, point: pdf.convert(point, to: $0)) }
    }

    /// Brings a part of a page to the middle, or to another point, as far as the edges allow it.
    private func show(_ place: Place, at point: CGPoint? = nil) {
        guard let scroll else { return }
        let point = point ?? middle
        let now = pdf.convert(place.point, from: place.page)
        let inset = scroll.adjustedContentInset
        let (left, top) = (scroll.contentOffset.x + now.x - point.x, scroll.contentOffset.y + now.y - point.y)
        let right = scroll.contentSize.width + inset.right - scroll.bounds.width
        let bottom = scroll.contentSize.height + inset.bottom - scroll.bounds.height
        scroll.contentOffset = CGPoint(
            x: max(min(left, right), -inset.left), y: max(min(top, bottom), -inset.top)
        )
    }

    // MARK: - Events

    @objc private func pageChanged() {
        guard let page = pdf.currentPage, let index = pdf.document?.index(for: page) else { return }
        if index != NSNotFound { onPage(index + 1) }
    }

    @objc private func tappedTwice(_ tap: UITapGestureRecognizer) {
        zoom(at: tap.location(in: pdf))
    }

    /// Enlarges the page around a point, or shows its whole width again.
    func zoom(at point: CGPoint) {
        guard let place = place(at: point) else { return }
        let isEnlarged = pdf.scaleFactor > pdf.minScaleFactor * 1.05
        UIView.animate(withDuration: UIAccessibility.isReduceMotionEnabled ? 0 : 0.3) {
            self.pdf.scaleFactor = self.pdf.minScaleFactor * (isEnlarged ? 1 : Self.doubleTapped)
            self.pdf.layoutIfNeeded()
            self.show(place, at: point)
        }
    }
}

extension PaperView: UIGestureRecognizerDelegate {
    /// PDFKit has two taps of its own, for another zoom and for the selection of a word. They wait for these two taps
    /// to fail, which they do not. A word can still be selected with a long press.
    func gestureRecognizer(
        _ recognizer: UIGestureRecognizer, shouldBeRequiredToFailBy other: UIGestureRecognizer
    ) -> Bool { (other as? UITapGestureRecognizer)?.numberOfTapsRequired == 2 }

    /// The recognizers for links and for the selection go on.
    func gestureRecognizer(
        _ recognizer: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer
    ) -> Bool { true }
}
