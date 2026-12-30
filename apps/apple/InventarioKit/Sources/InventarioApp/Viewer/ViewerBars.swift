import InventarioCore
import SwiftUI

/// The title, the buttons and the small pictures around a file.
struct ViewerBars: View {
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.horizontalSizeClass) private var width
    @Environment(\.verticalSizeClass) private var height
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorSchemeContrast) private var contrast

    private var solid: Bool { reduceTransparency || contrast == .increased }

    /// The row at the top.
    static let minimumHeight: CGFloat = BarSize.row + 6

    let model: ViewerModel
    let close: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            top
                .onGeometryChange(for: CGFloat.self, of: \.size.height) { model.barHeight = $0 }
                .background {
                    if solid { Color.black.ignoresSafeArea(edges: .top) }
                }
            Spacer(minLength: 0)
            if model.hasStrip { ViewerStrip(model: model) }
        }
        .background(alignment: .top) { if !solid { shade } }
        .tint(.white)
    }

    /// The color behind the file, so that the row and the status bar can be read over a white page.
    private var shade: some View {
        let color = model.file?.isPhoto != false ? Color.black : Color(ViewerColor.paper)
        return LinearGradient(
            stops: [
                .init(color: color.opacity(0.8), location: 0),
                .init(color: color.opacity(0.6), location: 0.7),
                .init(color: color.opacity(0), location: 1)
            ],
            startPoint: .top, endPoint: .bottom
        )
        .frame(height: model.barHeight + 28)
        .ignoresSafeArea(edges: .top)
        .allowsHitTesting(false)
    }

    // Three buttons can leave only an ellipsis for the file name on a narrow phone.
    // Keep the single row in landscape so the controls leave room for the file.
    private var stacked: Bool {
        width == .compact && height != .compact && typeSize.isAccessibilitySize
    }

    private var top: some View {
        GlassEffectContainer(spacing: BarSize.spacing) {
            VStack(spacing: BarSize.spacing) {
                HStack(spacing: BarSize.spacing) {
                    Button(action: close) {
                        Label(.Common.back, systemImage: "chevron.backward").labelStyle(.iconOnly).barSymbol()
                    }
                    .keyboardShortcut(.cancelAction)
                    .accessibilityIdentifier("close-viewer")
                    if stacked { Spacer(minLength: 0) } else { title.frame(maxWidth: .infinity) }
                    Button(action: model.share) {
                        Label(.Viewer.share, systemImage: "square.and.arrow.up").labelStyle(.iconOnly).barSymbol()
                            .opacity(model.isPreparing ? 0 : 1)
                            .overlay { if model.isPreparing { ProgressView() } }
                    }
                    .background { ShareSheet(model: model) }
                    .disabled(model.isPreparing)
                    .accessibilityIdentifier("share-file")
                    ViewerMenu(model: model)
                }
                .buttonStyle(.glass)
                .buttonBorderShape(.circle)
                if stacked { title }
            }
        }
        .padding(.horizontal, BarSize.margin)
        .padding(.vertical, 5)
        .frame(minHeight: Self.minimumHeight)
    }

    private var title: some View {
        VStack(spacing: 1) {
            Text(verbatim: model.file?.title ?? "")
                .font(.subheadline.weight(.semibold))
                .minimumScaleFactor(0.65)
                .lineLimit(1)
                .truncationMode(.middle)
            if model.files.count > 1 {
                Text(.Viewer.position(model.current + 1, model.files.count))
                    .font(.footnote.weight(.semibold))
                    .monospacedDigit()
                    .foregroundStyle(.white)
                    .minimumScaleFactor(0.65)
                    .lineLimit(1)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 5)
        .frame(minHeight: BarSize.button)
        .glassEffect(.viewer, in: .capsule)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
        .accessibilityShowsLargeContentViewer { Text(verbatim: model.file?.title ?? "") }
        .accessibilityIdentifier("viewer-title")
    }
}

extension Glass {
    /// The glass of the viewer, dark enough for white text over any file.
    static var viewer: Glass { .regular.tint(.black.opacity(0.5)) }
}

/// What a person can do with the file.
private struct ViewerMenu: View {
    @Environment(\.open) private var open
    let model: ViewerModel

    var body: some View {
        Menu {
            ForEach(Array(model.menu.enumerated()), id: \.offset) { _, entry in button(for: entry) }
        } label: {
            Label(.Viewer.attachmentActions, systemImage: "ellipsis").labelStyle(.iconOnly).barSymbol()
                .opacity(model.change.isBusy ? 0 : 1)
                .overlay { if model.change.isBusy { ProgressView() } }
        }
        .disabled(model.change.isBusy)
        .accessibilityIdentifier("file-actions")
    }

    @ViewBuilder private func button(for entry: ViewerModel.Entry) -> some View {
        switch entry {
        case .open(let owner):
            if let route = owner.route {
                Button(.Viewer.openNamed(owner.entityName), systemImage: owner.symbol) { open(route) }
            }
        case .save:
            Button(.Viewer.saveToDevice, systemImage: "square.and.arrow.down", action: model.save)
                .disabled(model.isPreparing)
        case .openElsewhere:
            Button(.Viewer.openElsewhere, systemImage: "arrow.up.forward.app", action: model.share)
                .disabled(model.isPreparing)
        case .setCover:
            Button(.Viewer.setCover, systemImage: "photo.badge.checkmark", action: model.setCover)
        case .unlink:
            Section {
                Button(.Viewer.unlinkFile, systemImage: "minus.circle", role: .destructive) {
                    model.asksForRemoval = true
                }
            }
        }
    }
}

/// The small pictures of all files. A tap shows one of them.
struct ViewerStrip: View {
    static let height: CGFloat = 76
    private static let side: CGFloat = 48
    /// More pictures than this are never measured, because no window has room for them.
    private static let most = 30

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let model: ViewerModel

    var body: some View {
        Group {
            if model.files.count > Self.most {
                scrolling
            } else {
                // A few files leave the rest of the row to the photo.
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 6) { tiles }.padding(.horizontal, 8)
                    scrolling
                }
            }
        }
        .frame(height: Self.side + 12)
        .clipShape(.rect(cornerRadius: 18))
        .glassEffect(.viewer, in: .rect(cornerRadius: 18))
        .padding(.horizontal, BarSize.margin)
        .padding(.vertical, 8)
    }

    private var scrolling: some View {
        ScrollViewReader { place in
            ScrollView(.horizontal) {
                LazyHStack(spacing: 6) { tiles }.padding(.horizontal, 8)
            }
            .scrollIndicators(.hidden)
            .onAppear { place.scrollTo(model.current, anchor: .center) }
            .onChange(of: model.current) {
                withAnimation(reduceMotion ? nil : .default) { place.scrollTo(model.current, anchor: .center) }
            }
        }
    }

    private var tiles: some View {
        ForEach(Array(model.files.enumerated()), id: \.offset) { index, file in
            Button {
                model.choose(index)
            } label: {
                picture(of: file, isCurrent: index == model.current)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(Text(verbatim: file.title))
            .accessibilityAddTraits(index == model.current ? .isSelected : [])
            .accessibilityIdentifier("viewer-tile")
        }
    }

    @ViewBuilder private func picture(of file: Attachment, isCurrent: Bool) -> some View {
        Group {
            if file.isPhoto {
                PreviewImage(file, size: .row)
            } else {
                Image(systemName: file.symbol).font(.title3).foregroundStyle(.white)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(.white.opacity(0.12))
            }
        }
        .frame(width: Self.side, height: Self.side)
        .clipShape(.rect(cornerRadius: 10))
        .overlay {
            RoundedRectangle(cornerRadius: 10).strokeBorder(.white, lineWidth: isCurrent ? 2.5 : 0)
        }
        .opacity(isCurrent ? 1 : 0.7)
        .contentShape(.rect)
    }
}

/// Asks before a file leaves the item, and lets the person choose a place for a file.
struct ViewerQuestions: ViewModifier {
    @Bindable var model: ViewerModel
    let close: () -> Void

    func body(content: Content) -> some View {
        content
            .alert(Text(.Viewer.unlinkFile), isPresented: $model.asksForRemoval) {
                Button(.Viewer.unlinkFile, role: .destructive) { model.unlink(onDone: close) }
                    .accessibilityIdentifier("confirm-unlink-file")
                Button(.Common.cancel, role: .cancel) {}
            } message: {
                Text(.Viewer.unlinkFileConfirmation)
            }
            // The exporter of files would leave a copy of each one in the folders of the app.
            .fileMover(isPresented: Binding { model.fileToSave != nil } set: { _ in }, file: model.fileToSave) {
                model.saved($0)
            } onCancellation: {
                model.shared()
            }
    }
}

/// Opens the sheet of the system that gives a file to another app. It is not a `ShareLink`, because the file has to be
/// there first and to go away afterward. On an iPad the sheet is a popover next to this view.
private struct ShareSheet: UIViewControllerRepresentable {
    let model: ViewerModel

    func makeUIViewController(context: Context) -> UIViewController { UIViewController() }

    func updateUIViewController(_ anchor: UIViewController, context: Context) {
        guard case .share(let file) = model.handOff, anchor.presentedViewController == nil else { return }
        let sheet = UIActivityViewController(activityItems: [file], applicationActivities: nil)
        sheet.popoverPresentationController?.sourceView = anchor.view
        sheet.completionWithItemsHandler = { [model, weak anchor] activity, isDone, _, _ in
            // Somebody who leaves one app without sending the file can choose another one, and the sheet stays for it.
            if activity == nil || isDone { return model.shared() }
            Task {
                try? await Task.sleep(for: .seconds(1))
                if anchor?.presentedViewController == nil { model.shared() }
            }
        }
        // The window has to know the anchor first.
        Task { anchor.present(sheet, animated: true) }
    }
}
