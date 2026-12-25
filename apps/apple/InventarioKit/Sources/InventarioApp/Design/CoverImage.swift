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

    private struct Loaded {
        let fileID: String
        let size: CoverSize
        let picture: CGImage
    }

    private let cover: ItemCover?
    private let size: CoverSize
    private let symbol: String

    @Environment(\.files) private var files
    /// It goes away with a row that is far from the screen. Then only the cache can have the picture, and that has a
    /// limit.
    @State private var loaded: Loaded?

    /// `symbol` is the name of a system symbol.
    public init(_ cover: ItemCover?, size: CoverSize, symbol: String) {
        self.cover = cover
        self.size = size
        self.symbol = symbol
    }

    public var body: some View {
        ZStack {
            if let picture {
                Color.clear
                    .overlay { Image(decorative: picture, scale: 1).resizable().scaledToFill() }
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
        // The parts of the picture that are cut off take no taps.
        .contentShape(.rect)
        .accessibilityHidden(true)
        .task(id: Request(cover: cover, size: size, files: files.map { ObjectIdentifier($0) })) { await load() }
    }

    /// The picture in this size, or as good as it is there. The one of another file is never shown.
    private var picture: CGImage? {
        guard let cover else { return nil }
        let own = loaded.flatMap { $0.fileID == cover.fileID ? $0 : nil }
        if let own, own.size == size { return own.picture }
        return files?.cached(cover.fileID, size) ?? own?.picture
    }

    private func load() async {
        guard let files, let cover, let picture = try? await files.picture(of: cover, size), !Task.isCancelled else {
            return
        }
        loaded = Loaded(fileID: cover.fileID, size: size, picture: picture)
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
