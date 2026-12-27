import InventarioCore
import SwiftUI

/// One file over the whole window, and what there is instead while it loads or when there is nothing to show.
struct FilePageView: View {
    let page: FilePage
    let model: ViewerModel
    let backdrop: Backdrop
    /// Closes the viewer when a finger has taken the photo out of it.
    let left: () -> Void

    var body: some View {
        ZStack {
            content
            if page.kind == .other || page.hasNothing { noPreview.padding(model.covered) }
            if let failure = page.failure {
                // A phone on its side is too low for the largest text.
                ViewThatFits(in: .vertical) {
                    notice(of: failure)
                    ScrollView { notice(of: failure) }
                }
                .padding(model.covered)
            } else if page.isLoading {
                LoadingFile(page: page).padding(model.covered)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .tint(Color.accentColor)
    }

    @ViewBuilder private var content: some View {
        switch page.content {
        case .pdf(let document): PaperPage(document: document, title: page.file.title, covered: model.covered)
        case .text(let text): TextPage(text: text, title: page.file.title, covered: model.covered)
        case .office(let file):
            OfficePage(
                file: file, title: page.file.title, bottom: model.covered.bottom, drawn: page.draw, refused: page.refuse
            )
            .padding(.top, model.covered.top)
            .padding(.leading, model.covered.leading)
            .padding(.trailing, model.covered.trailing)
            // White paper without a word would hide the sign that the file is on its way.
            .opacity(page.isDrawn ? 1 : 0)
        case .media(let file):
            MediaPage(file: file, title: page.file.title, drawn: page.draw, refused: page.refuse).padding(model.covered)
        case .photo, .nothing, nil: photo
        }
    }

    @ViewBuilder private var photo: some View {
        if page.kind == .photo, let picture = page.picture {
            ZoomPhoto(
                picture: picture, title: page.file.title, isOpen: page.isOpen,
                events: ZoomView.Events(
                    tapped: model.tap, enlarged: model.enlarge, dragged: model.drag,
                    fade: { [view = backdrop.view] in view.alpha = $0 }, home: model.home, left: left
                )
            )
        }
    }

    /// The small picture of a photo stays in sight behind the text.
    private func notice(of failure: Failure) -> some View {
        FailureRow(failure, retry: model.retry)
            .frame(maxWidth: 360)
            .fixedSize(horizontal: false, vertical: true)
            .background { if page.picture != nil { PhotoCard() } }
            .padding(.horizontal, 24)
            .frame(maxWidth: .infinity)
    }

    private var noPreview: some View {
        ScrollView {
            VStack(spacing: 16) {
                Image(systemName: page.file.symbol).font(.system(size: 56)).foregroundStyle(.brandMuted)
                    .accessibilityHidden(true)
                Text(verbatim: page.file.title).font(.title3.weight(.semibold))
                Text(.Viewer.noPreview).foregroundStyle(.brandMuted)
                Button(.Viewer.openElsewhere, systemImage: "square.and.arrow.up", action: model.share)
                    .buttonStyle(.bordered)
                    .buttonBorderShape(.capsule)
                    .disabled(model.isPreparing)
                    .padding(.top, 8)
                    .accessibilityIdentifier("open-elsewhere")
            }
            .multilineTextAlignment(.center)
            .padding(24)
            .frame(maxWidth: .infinity)
        }
        .scrollBounceBehavior(.basedOnSize)
        .defaultScrollAnchor(.center, for: .alignment)
    }
}

/// The ground of a text on a photo.
private struct PhotoCard: View {
    var body: some View { Color.clear.glassEffect(.viewer, in: .rect(cornerRadius: 22)) }
}

/// Tells that a file is on its way, and how much of a large one is there.
private struct LoadingFile: View {
    /// The bytes from which on a person wants to know how long it still takes.
    private static let large = 3_000_000

    @State private var isDue = false
    let page: FilePage

    var body: some View {
        VStack(spacing: 12) {
            if let size, let arrived = page.arrived {
                ProgressView(value: Double(min(arrived, size)), total: Double(size)).frame(width: 160)
                Text(verbatim: "\(Self.text(arrived)) / \(Self.text(size))").font(.footnote).monospacedDigit()
            } else {
                ProgressView().controlSize(page.picture == nil ? .large : .regular)
            }
        }
        .padding(16)
        .background { if page.picture != nil { PhotoCard() } }
        .frame(maxHeight: .infinity, alignment: page.picture == nil ? .center : .bottom)
        .padding(.bottom, page.picture == nil ? 0 : 12)
        .opacity(isDue ? 1 : 0)
        .allowsHitTesting(false)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("loading-file")
        .task {
            // Most files are there in a moment, and a sign for it would only flicker.
            try? await Task.sleep(for: .milliseconds(page.picture == nil ? 300 : 1000))
            withAnimation { isDue = true }
        }
    }

    private var size: Int? { page.file.size.flatMap { $0 >= Self.large ? $0 : nil } }

    private static func text(_ bytes: Int) -> String { Int64(bytes).formatted(.byteCount(style: .file)) }
}

/// A photo in a `ZoomView`.
struct ZoomPhoto: UIViewRepresentable {
    let picture: CGImage
    let title: String
    let isOpen: Bool
    let events: ZoomView.Events

    func makeUIView(context: Context) -> ZoomFrame { ZoomFrame() }

    func updateUIView(_ view: ZoomFrame, context: Context) {
        view.zoom.events = events
        view.zoom.accessibilityLabel = title
        if !isOpen, view.zoom.isEnlarged { view.zoom.rest() }
        view.zoom.show(picture)
    }
}

extension Attachment {
    /// The symbol of what the file is.
    var symbol: String {
        switch mimeType {
        case let type where type.hasPrefix("image/"): "photo"
        case let type where type.hasPrefix("video/"): "film"
        case let type where type.hasPrefix("audio/"): "waveform"
        case "application/zip", "application/x-zip-compressed": "doc.zipper"
        case "application/pdf": "doc.richtext"
        case let type where type.hasPrefix("text/") || type == "application/json": "doc.text"
        default: "doc"
        }
    }
}
