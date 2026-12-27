import InventarioCore
import SwiftUI

/// The two levels of places, as the tab shows them.
enum PlacesForm: Equatable {
    struct Section: Equatable, Identifiable {
        let location: Location
        let areas: [Area]
        var id: Location.ID { location.id }
    }

    /// Nobody knows the places yet.
    case unknown
    case empty
    /// With one location its level says nothing, so its areas take the whole page.
    case single(Section)
    case several([Section])

    init(_ workspace: Workspace) {
        let sections = workspace.knownLocations.map { location in
            Section(location: location, areas: workspace.areas(in: location.id))
        }
        self = switch sections.count {
        case 0: workspace.hasLoadedPlaces ? .empty : .unknown
        case 1: .single(sections[0])
        default: .several(sections)
        }
    }

    /// Everything that has to be a tile or a row.
    var sections: [Section] {
        switch self {
        case .unknown, .empty: []
        case .single(let section): [section]
        case .several(let sections): sections
        }
    }
}

/// A location or an area, as a page and a row show it.
struct PlaceLook: Equatable, Identifiable {
    let kind: PlaceKind
    let id: String
    let name: String
    /// Blank for a place without a picture.
    let icon: String
    /// "8 items", and nil for a place without any.
    let count: String?
    /// "8 items · €450". A value of nothing is not worth a word.
    let total: String?
    /// The first line of the address of a location, and the location of an area when there are several.
    let whereabouts: String?

    init(_ area: Area, in workspace: Workspace) {
        let location = workspace.locations.first { $0.id == area.location }?.name
        self.init(
            .area, area.id, area.name, area.icon, whereabouts: workspace.hasSeveralLocations ? location : nil,
            in: workspace
        )
    }

    init(_ location: Location, in workspace: Workspace) {
        let line = location.address.split(whereSeparator: \.isNewline).first { !$0.allSatisfy(\.isWhitespace) }
        self.init(
            .location, location.id, location.name, location.icon,
            whereabouts: line.map { $0.trimmingCharacters(in: .whitespaces) }, in: workspace
        )
    }

    private init(
        _ kind: PlaceKind, _ id: String, _ name: String, _ icon: String, whereabouts: String?, in workspace: Workspace
    ) {
        self.kind = kind
        self.id = id
        self.name = name
        self.icon = icon
        self.whereabouts = whereabouts
        let total = workspace.places.totals[id]
        count = total.map { String(localized: .Places.itemCount($0.items)) }
        let value = total.flatMap { $0.value > 0 ? $0.value.money(in: workspace.inventory.currency) : nil }
        self.total = Self.line(count, value)
    }

    /// "8 items · Dlouhá 12"
    var about: String? { Self.line(count, whereabouts) }

    /// Something as long as a usual place.
    static let placeholder = PlaceLook("Living room", count: "12 items")

    private init(_ name: String, count: String) {
        (kind, id, self.name, icon, self.count, total, whereabouts) = (.area, "", name, "", count, count, nil)
    }

    private static func line(_ parts: String?...) -> String? {
        let parts = parts.compactMap { $0 }.filter { !$0.isBlank }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }
}

/// The picture of a place, or a symbol for one without.
struct PlaceIcon: View {
    private let icon: String
    private let size: CGFloat

    /// `size` is the height of the picture for the usual size of text.
    init(_ icon: String, size: CGFloat) {
        self.icon = icon
        self.size = size
    }

    var body: some View {
        // In the largest sizes the words need the room more.
        ScaledIcon(icon: icon, size: size).dynamicTypeSize(...DynamicTypeSize.accessibility1)
    }
}

private struct ScaledIcon: View {
    @ScaledMetric private var size: CGFloat
    private let icon: String

    init(icon: String, size: CGFloat) {
        self.icon = icon
        _size = ScaledMetric(wrappedValue: size, relativeTo: .body)
    }

    var body: some View {
        Group {
            if icon.isBlank {
                Image(systemName: "mappin.and.ellipse").font(.system(size: size * 0.74)).foregroundStyle(.tint)
            } else {
                // The picture of another app can be a longer text.
                Text(verbatim: icon).font(.system(size: size * 0.86)).lineLimit(1).minimumScaleFactor(0.3)
            }
        }
        .frame(width: size * 1.12, height: size)
        .accessibilityHidden(true)
    }
}
