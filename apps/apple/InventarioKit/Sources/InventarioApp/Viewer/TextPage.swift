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
