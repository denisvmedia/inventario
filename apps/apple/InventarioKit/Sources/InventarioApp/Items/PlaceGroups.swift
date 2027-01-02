import InventarioCore
import SwiftUI

/// Rows of a list that belong together, with what stands above them.
struct ListGroup<Row: Identifiable>: Identifiable {
    /// What a group is about. Nil for a list in one piece.
    let place: GroupPlace?
    let rows: [Row]
    var id: String { place?.id ?? "" }
}

extension ListGroup: Equatable where Row: Equatable {}

/// The place of a group of items. The first group of a location also names the location, when there are several.
struct GroupPlace: Hashable, Identifiable {
    enum Kind: Hashable {
        case area(Area.ID)
        /// For items in an area that the lists do not have, such as a new one.
        case unknown
        /// For items without an area.
        case unassigned
    }

    let kind: Kind
    /// The location that begins here.
    let location: Location.ID?

    var id: String {
        switch kind {
        case .area(let id): "area-\(id)"
        case .unknown: "unknown"
        case .unassigned: "unassigned"
        }
    }
}

/// The locations and areas in the order in which a list shows them.
struct PlaceOrder: Equatable {
    let locations: [Location]
    let areas: [Area]

    /// The items by location and area. In each group they keep their order. What has no area comes last.
    func groups(of items: [ListedItem], namesLocations: Bool) -> [ListGroup<ListedItem>] {
        var byArea = Dictionary(grouping: items.filter { $0.area != nil }) { $0.area ?? "" }
        var groups: [ListGroup<ListedItem>] = []
        for location in locations {
            var isFirst = namesLocations && locations.count > 1
            for area in areas where area.location == location.id {
                guard let rows = byArea.removeValue(forKey: area.id) else { continue }
                let place = GroupPlace(kind: .area(area.id), location: isFirst ? location.id : nil)
                groups.append(ListGroup(place: place, rows: rows))
                isFirst = false
            }
        }
        func add(_ kind: GroupPlace.Kind, _ rows: [ListedItem]) {
            if !rows.isEmpty { groups.append(ListGroup(place: GroupPlace(kind: kind, location: nil), rows: rows)) }
        }
        add(.unknown, items.filter { $0.area.map { byArea[$0] != nil } ?? false })
        add(.unassigned, items.filter { $0.area == nil })
        return groups
    }
}

extension Workspace {
    /// Nil until the server has said which places there are. Without them every item would look misplaced.
    var placeOrder: PlaceOrder? {
        guard hasLoadedPlaces else { return nil }
        return PlaceOrder(locations: knownLocations, areas: areas.filter { !places.deleted.contains($0.id) })
    }
}

/// The heading of a group: the location when it begins here, and the area with the number of its items. Each leads to
/// its page.
struct GroupHead: View {
    @Environment(\.open) private var open
    let place: GroupPlace
    let count: Int
    let workspace: Workspace

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if let id = place.location, let location = workspace.look(of: .location, id) {
                link(.place(.location, id: id), id: "group-location", spoken: location.name) {
                    PlaceIcon(location.icon, size: 28)
                    Text(verbatim: location.name).font(.title2.bold())
                }
            }
            switch place.kind {
            case .area(let id):
                if let area = workspace.look(of: .area, id) {
                    // The location is out of sight for most areas.
                    link(.place(.area, id: id), id: "group-area", spoken: spoken(area)) {
                        PlaceIcon(area.icon, size: 28)
                        title(Text(verbatim: area.name))
                    }
                }
            case .unknown: plain(.Items.unknownPlace, "questionmark", id: "group-unknown")
            case .unassigned: plain(.Items.unassigned, "mappin.slash", id: "group-unassigned")
            }
        }
        .foregroundStyle(Color.primary)
        .textCase(nil)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func title(_ name: Text) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            name.font(.title3.weight(.semibold))
            Text(count, format: .number).font(.subheadline).foregroundStyle(.brandMuted)
        }
    }

    private func spoken(_ area: PlaceLook) -> String {
        [area.name, area.whereabouts, String(localized: .Places.itemCount(count))].compactMap { $0 }
            .joined(separator: ", ")
    }

    /// A group that has no page.
    private func plain(_ name: LocalizedStringResource, _ symbol: String, id: String) -> some View {
        HStack(spacing: 8) {
            Image(systemName: symbol).foregroundStyle(.tint).frame(width: 32).accessibilityHidden(true)
            title(Text(name))
        }
        .frame(minHeight: BarSize.button)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
        .accessibilityIdentifier(id)
    }

    private func link(
        _ route: Route, id: String, spoken: String, @ViewBuilder _ label: () -> some View
    ) -> some View {
        Button { open(route) } label: {
            HStack(spacing: 8) {
                label()
                PlaceChevron()
            }
            .multilineTextAlignment(.leading)
            .frame(minHeight: BarSize.button)
            .contentShape(.rect)
        }
        .buttonStyle(QuietPress())
        .keyboardRow { open(route) }
        .hoverEffect(.highlight)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: spoken))
        .accessibilityAddTraits([.isButton, .isHeader])
        .accessibilityAction { open(route) }
        .accessibilityIdentifier(id)
    }
}
