import InventarioCore
import SwiftUI

/// The photos of an item as tiles and its documents as rows.
struct ItemFilesSection: View {
    @ScaledMetric(relativeTo: .body) private var side: CGFloat = 84
    /// Nil until they are there.
    let files: [Attachment]?
    /// The photos in the order of the strip.
    let photos: [ItemPhoto]
    let isLoading: Bool
    let failure: Failure?
    /// The files that are on their way to the item. `showUploads` leads to the row that says more about them.
    let uploads: [Upload]
    let showUploads: () -> Void
    /// Nil for a person who may only look.
    let attaching: Attaching?
    /// Shows a file over the whole window. Without it a file is no button.
    let open: ((Attachment.ID) -> Void)?
    let retry: () -> Void

    var body: some View {
        // Another part of the page can already say why there is nothing here. A file can be added all the same.
        if files != nil || !photos.isEmpty || isLoading || failure != nil || attaching != nil {
            PageSection(.Item.photosAndDocuments) {
                if !uploads.isEmpty { UploadsLine(files: uploads, show: showUploads) }
                if !photos.isEmpty { tiles }
                ForEach(documents) { file in document(file) }
                if let failure {
                    FailureRow(failure, retry: retry)
                } else if isLoading {
                    PageRowsSkeleton(count: 1)
                } else if files != nil, photos.isEmpty, documents.isEmpty {
                    Text(.Item.noFiles).foregroundStyle(.brandMuted).pageRow()
                }
            } accessory: {
                if let attaching {
                    AttachMenu(attaching: attaching) {
                        Label(.Uploads.add, systemImage: "plus").font(.body)
                    }
                    .accessibilityIdentifier("add-files")
                }
            }
        }
    }

    var documents: [Attachment] { (files ?? []).filter { !$0.isPicture } }

    @ViewBuilder private var tiles: some View {
        let minimum = min(side, 132)
        // On iOS 26 scrolling the first row into view can leave a lazy grid measuring
        // its rows indefinitely. Lay out up to one camera batch directly. Keep larger
        // collections lazy so opening an item does not fetch every thumbnail at once.
        if #unavailable(iOS 27), photos.count <= 10 {
            PhotoTileLayout(minimum: minimum) { buttons }
                .padding(12)
        } else {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: minimum), spacing: 8)], spacing: 8) { buttons }
                .padding(12)
        }
    }

    private var buttons: some View {
        ForEach(photos) { photo in
            FileButton(open: open.map { open in { open(photo.id) } }) {
                CoverImage(photo.cover, size: .tile, symbol: "photo")
                    .aspectRatio(1, contentMode: .fit)
                    .clipShape(.rect(cornerRadius: 14))
                    .viewerSource(.list(photo.id), corner: 14)
            }
            .accessibilityElement(children: .combine)
            .accessibilityLabel(Text(verbatim: photo.file?.title ?? String(localized: .Item.photoFileName)))
            .accessibilityAddTraits(.isImage)
            .accessibilityHint(open == nil ? Text(verbatim: "") : Text(.Item.openPhoto))
            .accessibilityIdentifier("photo-tile")
        }
    }

    private func document(_ file: Attachment) -> some View {
        FileButton(open: open.map { open in { open(file.id) } }) {
            HStack(spacing: 14) {
                FileSign(file: file)
                VStack(alignment: .leading, spacing: 2) {
                    FileTitle(file.title)
                    Text(verbatim: file.details).font(.subheadline).foregroundStyle(.brandMuted)
                }
            }
            .pageRow()
            .viewerSource(.list(file.id))
        }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("document")
    }
}

/// The same square cells and gaps as the adaptive photo grid, including a partial last row.
struct PhotoTileLayout: Layout {
    let minimum: CGFloat
    private let gap: CGFloat = 8

    private func grid(width: CGFloat) -> (columns: Int, side: CGFloat) {
        let capacity = ((width + gap) / (minimum + gap)).rounded(.down)
        let columns = max(1, Int(exactly: capacity) ?? 1)
        return (columns, (width + gap) / CGFloat(columns) - gap)
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        guard !subviews.isEmpty else { return .zero }
        let width = proposal.width.flatMap { $0.isFinite ? $0 : nil } ?? minimum
        let (columns, side) = grid(width: width)
        let rows = (subviews.count - 1) / columns + 1
        return CGSize(width: width, height: CGFloat(rows) * (side + gap) - gap)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let (columns, side) = grid(width: bounds.width)
        let offer = ProposedViewSize(width: side, height: side)
        for (index, view) in subviews.enumerated() {
            let left = bounds.minX + CGFloat(index % columns) * (side + gap)
            let top = bounds.minY + CGFloat(index / columns) * (side + gap)
            view.place(at: CGPoint(x: left, y: top), proposal: offer)
        }
    }
}

/// A file in front of its name. A scan shows what is on it.
struct FileSign: View {
    let file: Attachment
    var side: CGFloat = 44
    /// What stands for a file without a picture.
    var symbol = "doc.text"

    var body: some View {
        Group {
            if file.isPhoto {
                PreviewImage(file, size: .row)
            } else {
                // The size of the tile does not follow the text, so the symbol does not, either.
                Image(systemName: symbol).font(.system(size: side * 0.39)).foregroundStyle(.tint)
            }
        }
        .frame(width: side, height: side)
        .background(.fill.tertiary, in: .rect(cornerRadius: side * 0.23))
        .clipShape(.rect(cornerRadius: side * 0.23))
        .accessibilityHidden(true)
    }
}

/// The name of a file in a row. Large text gets more lines, or many names would look the same.
struct FileTitle: View {
    @Environment(\.dynamicTypeSize) private var typeSize
    private let title: String

    init(_ title: String) {
        self.title = title
    }

    var body: some View {
        Text(verbatim: title).lineLimit(typeSize.isAccessibilitySize ? 5 : 2)
    }
}

/// A file that a tap opens, when there is something that can show it.
private struct FileButton<Label: View>: View {
    let open: (() -> Void)?
    @ViewBuilder let label: Label

    var body: some View {
        if let open { Button(action: open) { label }.buttonStyle(PageRowStyle()) } else { label }
    }
}

/// The documents in other systems that the item points to.
struct LinkedDocumentsSection: View {
    @Environment(ItemSheets.self) private var sheets
    @Environment(\.openWeb) private var openWeb
    /// Nil on a server that knows no such links.
    let documents: [LinkedDocument]?
    let failure: Failure?
    /// What changes the links. Nil for a person who may only look.
    let acts: ItemActs?
    let retry: () -> Void

    var body: some View {
        if documents?.isEmpty == false || documents != nil && acts != nil || failure != nil {
            PageSection(.Item.linkedDocuments) {
                ForEach(documents ?? []) { document in row(document) }
                if let failure {
                    FailureRow(failure, retry: retry)
                } else if let acts {
                    Button {
                        sheets.form = .link(acts)
                    } label: {
                        Label(.Item.linkDocument, systemImage: "plus").foregroundStyle(.tint).pageRow()
                    }
                    .buttonStyle(PageRowStyle())
                    .accessibilityIdentifier("link-document")
                }
            }
        }
    }

    private func row(_ document: LinkedDocument) -> some View {
        HStack(spacing: 0) {
            Button {
                openWeb(WebAddress(document.address))
            } label: {
                HStack(spacing: 14) {
                    Image(systemName: "link")
                        .font(.system(size: 17))
                        .foregroundStyle(.tint)
                        .frame(width: 44, height: 44)
                        .background(.fill.tertiary, in: .rect(cornerRadius: 10))
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 2) {
                        FileTitle(document.title)
                        if let host = document.host {
                            Text(verbatim: host).font(.subheadline).foregroundStyle(.brandMuted)
                        }
                    }
                }
                .pageRow()
            }
            .buttonStyle(PageRowStyle())
            .copies(document.address)
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("linked-document")
            if let acts {
                Button {
                    acts.unwanted = document
                } label: {
                    Label(.Item.unlinkDocument, systemImage: "minus.circle")
                        .labelStyle(.iconOnly)
                        .foregroundStyle(.brandMuted)
                        .frame(width: 52, height: 52)
                        .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .disabled(acts.removal.isBusy)
                .accessibilityIdentifier("unlink-document")
            }
        }
    }
}
