import SwiftUI
import WebKit

// The web view of an office file. OfficeWatcher keeps it from loading an address.
// parity-ops: none, it shows a file on the device and nothing else
typealias OfficeView = WKWebView

/// A letter, a table or slides. WebKit draws them with the converter of Quick Look, but inside the app. So the viewer
/// gets to know when there is something to see and when the file is damaged, and a swipe leads to the next file.
/// `QLPreviewController` offers neither.
struct OfficePage: UIViewRepresentable {
    let file: URL
    let title: String
    /// What is covered at the bottom. The page goes on below it.
    let bottom: CGFloat
    let drawn: () -> Void
    let refused: () -> Void

    func makeCoordinator() -> OfficeWatcher { OfficeWatcher(drawn: drawn, refused: refused) }

    func makeUIView(context: Context) -> OfficeView {
        let options = WKWebViewConfiguration()
        options.defaultWebpagePreferences.allowsContentJavaScript = Self.isOffice(file)
        // Nothing of the file stays behind.
        options.websiteDataStore = .nonPersistent()
        let view = OfficeView(frame: .zero, configuration: options)
        view.navigationDelegate = context.coordinator
        // The paper is white. A file seldom says so, and the text is black.
        view.overrideUserInterfaceStyle = .light
        view.underPageBackgroundColor = ViewerColor.paper
        view.allowsLinkPreview = false
        view.scrollView.contentInsetAdjustmentBehavior = .never
        view.accessibilityIdentifier = "office"
        view.accessibilityLabel = title
        Task {
            guard let rules = try? await Self.withoutNetwork() else { return refused() }
            view.configuration.userContentController.add(rules)
            view.loadFileURL(file, allowingReadAccessTo: file)
        }
        return view
    }

    /// A picture in a file can have an address on the internet, whose owner would learn who opens the file and when.
    private static func withoutNetwork() async throws -> WKContentRuleList? {
        try await WKContentRuleListStore.default().compileContentRuleList(
            forIdentifier: "office", encodedContentRuleList: """
                [{"trigger": {"url-filter": "^https?:"}, "action": {"type": "block"}},
                 {"trigger": {"url-filter": "^wss?:"}, "action": {"type": "block"}}]
                """
        )
    }

    /// The tabs of a table are a script of the converter. A web page can have the name of a table, too, and then WebKit
    /// would run the scripts in it.
    private static func isOffice(_ file: URL) -> Bool {
        guard let handle = try? FileHandle(forReadingFrom: file) else { return false }
        defer { try? handle.close() }
        let start = try? handle.read(upToCount: 4)
        // An archive, and the container of the old formats.
        return start == Data([0x50, 0x4B, 0x03, 0x04]) || start == Data([0xD0, 0xCF, 0x11, 0xE0])
    }

    func updateUIView(_ view: OfficeView, context: Context) {
        guard view.scrollView.contentInset.bottom != bottom else { return }
        view.scrollView.contentInset.bottom = bottom
        view.scrollView.verticalScrollIndicatorInsets.bottom = bottom
    }
}

/// Follows an office file on its way to the screen, and keeps it from going anywhere else.
final class OfficeWatcher: NSObject, WKNavigationDelegate {
    private let drawn: () -> Void
    private let refused: () -> Void
    private var isDrawn = false

    init(drawn: @escaping () -> Void, refused: @escaping () -> Void) {
        self.drawn = drawn
        self.refused = refused
    }

    func webView(
        _ webView: OfficeView, decidePolicyFor action: WKNavigationAction
    ) async -> WKNavigationActionPolicy {
        guard let address = action.request.url else { return .cancel }
        switch address.scheme?.lowercased() {
        // The file itself. A link in it can name another one.
        case "file": return isDrawn ? .cancel : .allow
        case "http", "https", "mailto", "tel":
            // Only a tap opens an address, and never here.
            if action.navigationType == .linkActivated { await UIApplication.shared.open(address) }
            return .cancel
        // The parts of the file, such as the sheets of a table.
        case "x-apple-ql-id", "about": return .allow
        default: return .cancel
        }
    }

    func webView(_ webView: OfficeView, didFinish navigation: WKNavigation!) {
        isDrawn = true
        drawn()
    }

    func webView(_ webView: OfficeView, didFail navigation: WKNavigation!, withError error: any Error) { fail() }

    func webView(
        _ webView: OfficeView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: any Error
    ) { fail() }

    /// The file was too large for the memory of the device.
    func webViewWebContentProcessDidTerminate(_ webView: OfficeView) { refused() }

    /// A link that leads nowhere does not take the file away.
    private func fail() {
        if !isDrawn { refused() }
    }
}
