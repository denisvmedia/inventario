import InventarioCore
import SwiftUI

/// Photos and documents over the whole window. `start` is the position of the first one, and `item` the item whose page
/// has opened them.
///
/// The bars are its own, and not a navigation bar: they leave for a photo that gets larger and come back over it, and
/// the page below is in sight while a finger takes a photo away. A navigation bar moves what is under it.
struct ViewerScreen: View {
    @Environment(\.close) private var close
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(Banners.self) private var banners: Banners?
    @State private var first = Once<ViewerModel>()
    @State private var backdrop = Backdrop()
    private let workspace: Workspace
    private let files: [Attachment]
    private let start: Int
    private let item: String?

    init(_ workspace: Workspace, files: [Attachment], start: Int, item: String?) {
        self.workspace = workspace
        self.files = files
        self.start = start
        self.item = item
    }

    var body: some View {
        let model = first.value {
            let store = ViewerStore(workspace)
            Task { await store.clean() }
            return ViewerModel(
                files, start: start, item: item, in: workspace, banners: banners, store: store,
                service: workspace.connection
            )
        }
        ZStack {
            BackdropView(backdrop: backdrop, isBlack: model.file?.isPhoto != false).ignoresSafeArea()
            pages(of: model).ignoresSafeArea()
        }
        .overlay {
            // Bars that are only transparent would stay there for VoiceOver.
            ZStack {
                if model.hasControls { ViewerBars(model: model, close: { close() }).transition(.opacity) }
            }
            .animation(reduceMotion ? nil : .easeInOut(duration: 0.2), value: model.hasControls)
        }
        .onGeometryChange(for: EdgeInsets.self, of: \.safeAreaInsets) { model.safeArea = $0 }
        .modifier(ViewerQuestions(model: model, close: { close() }))
        .modifier(ViewerBanners(banners: banners, room: model.covered.bottom))
        .statusBarHidden(!model.hasControls)
        .persistentSystemOverlays(model.hasControls ? .automatic : .hidden)
        .preferredColorScheme(.dark)
        .presentationBackground(.clear)
        .interactiveDismissDisabled()
        // The page below stays in the window.
        .accessibilityAddTraits(.isModal)
        .accessibilityAction(.escape) { close() }
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.didReceiveMemoryWarningNotification)) { _ in
            model.saveMemory()
        }
        .onChange(of: workspace.version) { model.retry() }
        .onAppear { if model.file == nil { close() } }
        .onDisappear { model.end() }
    }

    private func pages(of model: ViewerModel) -> some View {
        Pager(
            count: model.files.count, current: model.current, canTurn: !model.controls.isEnlarged && !model.isDragged,
            onTurn: model.turn, onRest: model.rest
        ) { [backdrop] index in
            FilePageView(page: model.page(index), model: model, backdrop: backdrop, left: close.withoutAnimation)
        }
    }
}

/// Shows the messages over the files, because the ones of the window are below them.
private struct ViewerBanners: ViewModifier {
    let banners: Banners?
    /// The height of what a message must not cover.
    let room: CGFloat

    func body(content: Content) -> some View {
        if let banners { content.modifier(BannerLayer(banners: banners, room: room)) } else { content }
    }
}

/// The color behind the files. A finger that takes a photo away changes it in every frame, so it is a view of UIKit.
final class Backdrop {
    let view = UIView()
}

private struct BackdropView: UIViewRepresentable {
    let backdrop: Backdrop
    /// Black shows a photo best. Behind a document it would look like a part that is missing.
    let isBlack: Bool

    func makeUIView(context: Context) -> UIView {
        backdrop.view.backgroundColor = color
        return backdrop.view
    }

    func updateUIView(_ view: UIView, context: Context) {
        guard view.backgroundColor != color else { return }
        UIView.animate(withDuration: 0.2) { view.backgroundColor = color }
    }

    private var color: UIColor { isBlack ? .black : ViewerColor.paper }
}

enum ViewerColor {
    static let paper = UIColor(white: 0.11, alpha: 1)
}
