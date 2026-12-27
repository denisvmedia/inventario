import InventarioCore
import SwiftUI

/// A place on the page below that a file opens out of, and that it goes back into.
enum ViewerSource: Hashable {
    /// A photo in the strip of an item.
    case strip(Attachment.ID)
    /// A tile or a row in a list of files.
    case list(Attachment.ID)

    /// The place for another file of the viewer. The strip has the photos of an item only, and it stays at the last one
    /// while a document is in sight.
    func moved(to file: Attachment) -> ViewerSource {
        switch self {
        case .strip: file.isPicture ? .strip(file.id) : self
        case .list: .list(file.id)
        }
    }
}

/// The places of the files on the page below the viewer.
@Observable
final class ViewerSources {
    struct Place {
        /// Where it is in the window.
        var frame: CGRect
        var corner: CGFloat
    }

    /// The one of the file in sight. Without one, the viewer comes from below.
    var current: ViewerSource?
    /// The one that is empty, because its photo is under a finger.
    var empty: ViewerSource?
    @ObservationIgnored fileprivate(set) var places: [ViewerSource: Place] = [:]

    /// Where the photo in sight goes when a finger lets it go. Nil when its place has been scrolled away.
    func home(in window: CGRect) -> Place? {
        guard let current, let place = places[current] else { return nil }
        return window.contains(CGPoint(x: place.frame.midX, y: place.frame.midY)) ? place : nil
    }
}

/// What a page needs to open files out of its views.
struct ViewerSpace {
    let sources: ViewerSources
    let names: Namespace.ID
}

extension EnvironmentValues {
    @Entry var viewerSpace: ViewerSpace?
}

extension View {
    /// The file of this view opens out of it.
    func viewerSource(_ source: ViewerSource, corner: CGFloat = 0) -> some View {
        modifier(OpensViewer(source: source, corner: corner))
    }
}

private struct OpensViewer: ViewModifier {
    @Environment(\.viewerSpace) private var space
    let source: ViewerSource
    let corner: CGFloat

    func body(content: Content) -> some View {
        if let space {
            content
                .opacity(space.sources.empty == source ? 0 : 1)
                .matchedTransitionSource(id: source, in: space.names) { $0.clipShape(.rect(cornerRadius: corner)) }
                .onGeometryChange(for: CGRect.self) {
                    $0.frame(in: .global)
                } action: {
                    space.sources.places[source] = ViewerSources.Place(frame: $0, corner: corner)
                }
                .onDisappear { space.sources.places[source] = nil }
        } else {
            content
        }
    }
}

/// The viewer comes out of its source, and goes back into the one of the last file.
struct ViewerTransition: ViewModifier {
    let space: ViewerSpace

    func body(content: Content) -> some View {
        if let source = space.sources.current {
            content.navigationTransition(.zoom(sourceID: source, in: space.names))
        } else {
            content
        }
    }
}
