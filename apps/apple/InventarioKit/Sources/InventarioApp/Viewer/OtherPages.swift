import QuickLook
import SwiftUI

/// The beginning of a text file. A part of it can be selected, which a `Text` does not offer.
struct TextPage: UIViewRepresentable {
    let text: String
    let title: String
    let covered: EdgeInsets

    func makeUIView(context: Context) -> UITextView {
        let view = UITextView()
        view.isEditable = false
        view.backgroundColor = .clear
        view.textColor = .white
        view.font = UIFontMetrics(forTextStyle: .footnote)
            .scaledFont(for: .monospacedSystemFont(ofSize: 13, weight: .regular))
        view.adjustsFontForContentSizeCategory = true
        view.contentInsetAdjustmentBehavior = .never
        view.alwaysBounceVertical = true
        view.accessibilityIdentifier = "text"
        view.accessibilityLabel = title
        view.text = text
        return view
    }

    func updateUIView(_ view: UITextView, context: Context) {
        let inset = UIEdgeInsets(top: covered.top, left: 0, bottom: covered.bottom, right: 0)
        guard view.contentInset != inset || view.textContainerInset.left != covered.leading + 12 else { return }
        let isAtTop = view.contentOffset.y <= -view.contentInset.top
        view.contentInset = inset
        view.verticalScrollIndicatorInsets = inset
        view.textContainerInset = UIEdgeInsets(
            top: 8, left: covered.leading + 12, bottom: 24, right: covered.trailing + 12
        )
        if isAtTop { view.contentOffset.y = -inset.top }
    }
}

/// What the system shows of a file, such as a film or a letter. It takes all touches, also those that would turn the
/// page.
struct SystemPreview: UIViewControllerRepresentable {
    final class Source: NSObject, QLPreviewControllerDataSource {
        let file: URL

        init(_ file: URL) { self.file = file }

        func numberOfPreviewItems(in controller: QLPreviewController) -> Int { 1 }

        func previewController(_ controller: QLPreviewController, previewItemAt index: Int) -> any QLPreviewItem {
            file as NSURL
        }
    }

    let file: URL

    func makeCoordinator() -> Source { Source(file) }

    func makeUIViewController(context: Context) -> QLPreviewController {
        let preview = PreviewController()
        preview.dataSource = context.coordinator
        return preview
    }

    func updateUIViewController(_ preview: QLPreviewController, context: Context) {}
}

/// The system draws a preview in another process. This one tells that something is on its way until that process has
/// started.
private final class PreviewController: QLPreviewController {
    private let sign = UIActivityIndicatorView(style: .large)

    override func viewDidLoad() {
        super.viewDidLoad()
        sign.color = .white
        sign.startAnimating()
        view.addSubview(sign)
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        sign.center = CGPoint(x: view.bounds.midX, y: view.bounds.midY)
        sign.isHidden = view.subviews.contains { $0 !== sign }
    }
}
