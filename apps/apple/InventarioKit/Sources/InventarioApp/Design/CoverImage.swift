import InventarioCore
import SwiftUI

extension EnvironmentValues {
    /// The pictures and files of the open inventory. Without it only symbols are shown.
    @Entry public var files: FileCache?
}

extension View {
    /// Gives the views inside the pictures and files of an inventory that opens now.
    public func files(_ cache: FileCache) -> some View {
        let shortages = NotificationCenter.default.publisher(for: UIApplication.didReceiveMemoryWarningNotification)
        return environment(\.files, cache)
            .task(id: ObjectIdentifier(cache)) { await cache.trim() }
            .onReceive(shortages) { _ in cache.forgetPictures() }
    }
}

/// The cover of an item, or a symbol while there is none. It fills the place that it gets, so the caller sets the size
/// and the shape.
///
/// A picture that is in memory is there in the first frame. Nothing says that one is loading or that it failed: that
/// would flicker in a list, and the list says itself when the server cannot be reached. VoiceOver skips the picture,
/// because it says nothing that the name next to it does not say.
public struct CoverImage: View {
    /// What the picture depends on. After a reload the links are others, so a picture that is still missing is tried
    /// again.
    private struct Request: Hashable {
        let cover: ItemCover?
        let size: CoverSize
        let files: ObjectIdentifier?
    }

    fileprivate struct Loaded {
        let fileID: String
        /// Nil for a picture in another size, which stands in for the right one.
        let size: CoverSize?
        let picture: CGImage
    }

    /// Holds the picture for as long as the view is on the screen. iOS 26 keeps the state and the last body of every
    /// row that a list has shown, so the state has only this, and the body draws nothing after the view has gone.
    @Observable @MainActor
    final class Holder {
        fileprivate var loaded: Loaded?
        fileprivate var isGone = false
    }

    private let cover: ItemCover?
    private let size: CoverSize
    private let symbol: String

    @Environment(\.files) private var files
    @State private var holder = Holder()

    /// `symbol` is the name of a system symbol.
    public init(_ cover: ItemCover?, size: CoverSize, symbol: String) {
        self.cover = cover
        self.size = size
        self.symbol = symbol
    }

    public var body: some View {
        ZStack {
            if picture != nil {
                Canvas { context, size in
                    guard let picture else { return }
                    let image = Image(decorative: picture, scale: 1).interpolation(.high)
                    context.draw(image, in: Self.filling(size, with: picture))
                }
                .clipped()
            } else {
                Rectangle()
                    .fill(.fill.tertiary)
                    .overlay {
                        GeometryReader { place in
                            let side = min(min(place.size.width, place.size.height) / 2, 40)
                            Image(systemName: symbol)
                                .resizable()
                                .scaledToFit()
                                .frame(width: side, height: side)
                                .foregroundStyle(.brandMuted)
                                .frame(width: place.size.width, height: place.size.height)
                        }
                    }
            }
        }
        .accessibilityHidden(true)
        .task(id: Request(cover: cover, size: size, files: files.map { ObjectIdentifier($0) })) { await load() }
        .onAppear { holder.isGone = false }
        // Then only the cache can have the picture, and that has a limit.
        .onDisappear { (holder.loaded, holder.isGone) = (nil, true) }
    }

    /// The picture in this size, or as good as it is there. The one of another file is never shown.
    private var picture: CGImage? {
        guard let cover, !holder.isGone else { return nil }
        let own = holder.loaded.flatMap { $0.fileID == cover.fileID ? $0 : nil }
        if let own, own.size == size { return own.picture }
        return files?.cached(cover.fileID, size) ?? own?.picture
    }

    private func load() async {
        guard !Task.isCancelled else { return }
        holder.isGone = false
        guard let files, let cover else { return }
        // The cache can lose its picture before the right one is there.
        if holder.loaded?.fileID != cover.fileID, let picture = files.cached(cover.fileID, size) {
            holder.loaded = Loaded(fileID: cover.fileID, size: nil, picture: picture)
        }
        guard let picture = try? await files.picture(of: cover, size), !Task.isCancelled else { return }
        holder.loaded = Loaded(fileID: cover.fileID, size: size, picture: picture)
    }

    /// The place of the whole picture when it covers the view. The view cuts off the rest.
    private static func filling(_ size: CGSize, with picture: CGImage) -> CGRect {
        let (width, height) = (CGFloat(picture.width), CGFloat(picture.height))
        let scale = max(size.width / width, size.height / height)
        let all = CGSize(width: width * scale, height: height * scale)
        return CGRect(
            x: (size.width - all.width) / 2, y: (size.height - all.height) / 2, width: all.width, height: all.height
        )
    }
}

/// The preview of a file, or the symbol of its type.
public struct PreviewImage: View {
    private let file: Attachment
    private let size: CoverSize

    public init(_ file: Attachment, size: CoverSize) {
        self.file = file
        self.size = size
    }

    public var body: some View {
        CoverImage(file.preview, size: size, symbol: file.isPhoto ? "photo" : "doc")
    }
}
