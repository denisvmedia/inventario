import InventarioCore
import SwiftUI

/// The photos of an item, one at a time. A swipe leads to the next one.
struct PhotoStrip: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let photos: [ItemPhoto]
    /// The name of the item.
    let name: String
    /// The photo in sight. Nil stands for the first one.
    @Binding var current: Attachment.ID?
    /// Shows a photo over the whole window. Without it a photo is no button.
    let open: ((Attachment.ID) -> Void)?

    var body: some View {
        ScrollView(.horizontal) {
            LazyHStack(spacing: 0) {
                ForEach(photos) { photo in
                    PhotoPage(photo: photo, isInSight: photo.id == shown)
                        .containerRelativeFrame(.horizontal)
                        .viewerSource(.strip(photo.id))
                        .onTapGesture { open?(photo.id) }
                }
            }
            .scrollTargetLayout()
        }
        .scrollTargetBehavior(.paging)
        .scrollPosition(id: $current)
        .scrollIndicators(.hidden)
        .scrollBounceBehavior(.basedOnSize, axes: .horizontal)
        .overlay(alignment: .bottomTrailing) { if photos.count > 1 { counter } }
        .accessibilityElement()
        .accessibilityLabel(Text(.Item.photoOf(name)))
        .accessibilityHint(open == nil ? Text(verbatim: "") : Text(.Item.openPhoto))
        .accessibilityValue(photos.count > 1 ? Text(verbatim: position) : Text(verbatim: ""))
        .accessibilityAddTraits(open == nil ? .isImage : [.isImage, .isButton])
        .accessibilityAdjustableAction { direction in
            switch direction {
            case .increment: move(by: 1)
            case .decrement: move(by: -1)
            @unknown default: break
            }
        }
        .accessibilityAction { if let shown { open?(shown) } }
        .accessibilityIdentifier("photos")
    }

    private var shown: Attachment.ID? { index.map { photos[$0].id } }

    /// The photo in sight can be gone after a reload.
    private var index: Int? {
        photos.firstIndex { $0.id == current } ?? (photos.isEmpty ? nil : 0)
    }

    private var position: String { "\((index ?? 0) + 1) / \(photos.count)" }

    private var counter: some View {
        Text(verbatim: position)
            .font(.footnote.weight(.semibold))
            .monospacedDigit()
            .dynamicTypeSize(...DynamicTypeSize.accessibility1)
            .foregroundStyle(.white)
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            .background(.black.opacity(0.55), in: .capsule)
            .padding(12)
    }

    private func move(by step: Int) {
        guard let index, photos.indices.contains(index + step) else { return }
        withAnimation(reduceMotion ? nil : .default) { current = photos[index + step].id }
    }
}

/// One photo: the small picture at once, and a sharp one when it is in sight and the network allows it.
private struct PhotoPage: View {
    private struct Request: Hashable {
        let id: Attachment.ID
        let isDue: Bool
    }

    /// Holds the sharp picture for as long as the photo is on the screen. iOS 26 keeps the state and the last body of
    /// every photo that the strip has shown, so neither of them has the picture itself.
    @Observable
    final class Holder {
        var sharp: CGImage?
    }

    /// The longer side of the sharp picture, in pixels.
    private static let sharpness = 1440

    @Environment(\.files) private var files
    @State private var holder = Holder()
    let photo: ItemPhoto
    let isInSight: Bool

    var body: some View {
        CoverImage(photo.cover, size: .detail, symbol: "photo")
            .overlay {
                if holder.sharp != nil {
                    Canvas { [holder] context, size in
                        guard let sharp = holder.sharp else { return }
                        context.draw(
                            Image(decorative: sharp, scale: 1).interpolation(.high), in: Self.filling(size, with: sharp)
                        )
                    }
                }
            }
            .clipped()
            .contentShape(.rect)
            .task(id: Request(id: photo.id, isDue: isInSight && photo.file != nil)) { await sharpen() }
            .onDisappear { holder.sharp = nil }
    }

    private func sharpen() async {
        guard isInSight, holder.sharp == nil, let file = photo.file, let files, await files.loadsUnasked(file) else {
            return
        }
        let sharp = try? await files.picture(ofOriginal: file, longerSide: Self.sharpness)
        // The photo can have left the screen in the meantime.
        if !Task.isCancelled { holder.sharp = sharp }
    }

    /// The place of the whole picture when it covers the view. The view cuts off the rest.
    private static func filling(_ size: CGSize, with picture: CGImage) -> CGRect {
        let (width, height) = (CGFloat(picture.width), CGFloat(picture.height))
        let scale = max(size.width / width, size.height / height)
        return CGRect(
            x: (size.width - width * scale) / 2, y: (size.height - height * scale) / 2,
            width: width * scale, height: height * scale
        )
    }
}
