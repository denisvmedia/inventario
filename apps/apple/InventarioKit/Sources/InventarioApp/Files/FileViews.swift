import InventarioCore
import SwiftUI

/// The picture of a file as a square, or the symbol of its kind with the word for it.
struct FilePicture: View {
    let file: Attachment

    var body: some View {
        Color.clear
            .aspectRatio(1, contentMode: .fit)
            .overlay {
                if file.isPhoto {
                    PreviewImage(file, size: .tile)
                } else {
                    VStack(spacing: 6) {
                        Image(systemName: file.symbol).font(.system(size: 34)).foregroundStyle(.tint)
                        Text(verbatim: file.kindText)
                            .font(.footnote.weight(.semibold))
                            .foregroundStyle(.primary)
                            .lineLimit(1)
                    }
                    .padding(8)
                }
            }
            .background(Color.brandSurface)
            .clipShape(.rect(cornerRadius: 14))
            .viewerSource(.list(file.id), corner: 14)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(Text(verbatim: file.kindText))
    }
}

/// The picture of a file with its name below it.
struct NamedFilePicture: View {
    @Environment(\.dynamicTypeSize) private var typeSize
    let file: Attachment

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            FilePicture(file: file)
            Text(verbatim: file.title)
                .font(.subheadline.weight(.medium))
                .foregroundStyle(.primary)
                // The compact grid uses one line. Once the reader asks for larger text,
                // grow the tile with its name instead of losing more letters at each step.
                .lineLimit(typeSize > .large ? nil : 1)
                .fixedSize(horizontal: false, vertical: true)
                // Keep the visible prefix contiguous with the full spoken title. The preview
                // already identifies the file type, even if the extension is out of sight.
                .truncationMode(.tail)
                .padding(.horizontal, 4)
                .accessibilityIdentifier("file-name")
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(.rect)
    }
}

/// The first thing that a file belongs to, and how many there are besides it.
struct OwnerLine: View {
    @Environment(\.dynamicTypeSize) private var typeSize
    let owners: [Attachment.Link]

    var body: some View {
        if let first = owners.first {
            HStack(spacing: 4) {
                Image(systemName: first.symbol).imageScale(.small)
                Text(verbatim: first.entityName).lineLimit(typeSize.isAccessibilitySize ? 3 : 1)
                if owners.count > 1 {
                    Text(verbatim: "+\(owners.count - 1)")
                        .fontWeight(.semibold)
                        .foregroundStyle(.primary)
                        .layoutPriority(1)
                }
            }
            .font(.footnote)
            .foregroundStyle(.tint)
        }
    }
}

/// A file as a picture with its name, and with what else it belongs to.
struct FileTile: View {
    let file: Attachment
    let others: [Attachment.Link]

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            NamedFilePicture(file: file)
            OwnerLine(owners: others).padding(.horizontal, 4)
        }
        .contentShape(.rect)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: spoken))
        .accessibilityIdentifier("file-tile")
    }

    private var spoken: String {
        ([file.title, file.kindText] + others.map(\.entityName)).joined(separator: ", ")
    }
}

/// What a long press on a file shows: the whole photo, or the complete name of a document.
struct FilePreview: View {
    @State private var picture: CGImage?
    let file: Attachment
    /// The pictures of the inventory. A preview is in a window of its own, so it gets them from the list.
    let cache: FileCache?

    var body: some View {
        if let picture = picture ?? cache?.cached(file.id, .detail) {
            Image(decorative: picture, scale: 1)
                .resizable()
                .scaledToFill()
                .frame(width: Self.size(of: picture).width, height: Self.size(of: picture).height)
                .task {
                    guard let preview = file.preview else { return }
                    self.picture = try? await cache?.picture(of: preview, .detail)
                }
        } else {
            HStack(spacing: 14) {
                Image(systemName: file.symbol).font(.system(size: 34)).foregroundStyle(.tint)
                VStack(alignment: .leading, spacing: 4) {
                    Text(verbatim: file.title).font(.headline)
                    Text(verbatim: file.details).font(.subheadline).foregroundStyle(.brandMuted)
                }
            }
            .padding(20)
            .frame(maxWidth: 340, alignment: .leading)
            .background(Color.brandSurface)
        }
    }

    /// The largest size for the shape of the picture that leaves room for the menu.
    private static func size(of picture: CGImage) -> CGSize {
        let (width, height) = (CGFloat(picture.width), CGFloat(picture.height))
        let scale = min(340 / width, 380 / height)
        return CGSize(width: width * scale, height: height * scale)
    }
}
