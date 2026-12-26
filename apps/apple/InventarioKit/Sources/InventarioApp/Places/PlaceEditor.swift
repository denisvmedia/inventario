import InventarioCore
import Observation

/// A place that somebody adds or changes.
enum PlaceEdit: Identifiable, Hashable {
    case newLocation
    /// The location is blank when the person has to choose it.
    case newArea(location: Location.ID)
    case place(PlaceKind, String)

    var id: Self { self }
}

/// The form for a location or an area, and what becomes of it.
@Observable
final class PlaceEditor {
    enum End: Equatable {
        case saved, deleted
    }

    let kind: PlaceKind
    /// Nil for a new place.
    let id: String?
    /// The location, or the area below it, is what the form is about.
    var location: LocationEntry
    var area: AreaEntry
    /// The pictures to choose from. One that another app has set comes first.
    let icons: [String]
    var asksToDelete = false
    let submission = Submission()
    /// The locations that an area can be in. With one there is nothing to choose.
    let locations: [Location]

    @ObservationIgnored private let start: (location: LocationEntry, area: AreaEntry)
    @ObservationIgnored private let workspace: Workspace
    @ObservationIgnored private let service: any PlaceService

    init(_ edit: PlaceEdit, in workspace: Workspace, service: (any PlaceService)? = nil) {
        self.workspace = workspace
        self.service = service ?? workspace.connection
        locations = workspace.locations
        var (location, area) = (LocationEntry(), AreaEntry())
        switch edit {
        case .newLocation: (kind, id) = (.location, nil)
        case .newArea(let parent):
            (kind, id) = (.area, nil)
            area = AreaEntry(in: parent)
        case .place(let kind, let id):
            (self.kind, self.id) = (kind, id)
            workspace.locations.first { $0.id == id }.map { location = LocationEntry($0) }
            workspace.areas.first { $0.id == id }.map { area = AreaEntry($0) }
        }
        (self.location, self.area) = (location, area)
        start = (location, area)
        let (known, icon) = kind == .area ? (AreaEntry.icons, area.icon) : (LocationEntry.icons, location.icon)
        icons = icon.isBlank || known.contains(icon) ? known : [icon] + known
    }

    var name: String {
        get { kind == .area ? area.name : location.name }
        set { if kind == .area { area.name = newValue } else { location.name = newValue } }
    }

    var icon: String {
        get { kind == .area ? area.icon : location.icon }
        set { if kind == .area { area.icon = newValue } else { location.icon = newValue } }
    }

    var hasLocations: Bool { kind == .area && locations.count > 1 }
    var isComplete: Bool { kind == .area ? area.isComplete : location.isComplete }
    var isEdited: Bool { (location, area) != start }

    /// The name that the place has on the server.
    var oldName: String { kind == .area ? start.area.name : start.location.name }

    func save(onEnd: @escaping (End) -> Void) {
        guard isComplete else { return }
        submission.run { [service, workspace, kind, id, location, area] in
            if kind == .area {
                try await service.save(area, as: id, in: workspace.inventory)
            } else {
                try await service.save(location, as: id, in: workspace.inventory)
            }
        } onSuccess: { [workspace] in
            onEnd(.saved)
            workspace.reload()
        }
    }

    func delete(onEnd: @escaping (End) -> Void) {
        guard let id else { return }
        let gone = [id] + (kind == .location ? workspace.areas(in: id).map(\.id) : [])
        submission.run { [service, workspace, kind] in
            try await service.delete(kind, id, in: workspace.inventory)
        } onSuccess: { [workspace] in
            workspace.places.delete(gone)
            onEnd(.deleted)
            workspace.reload()
        }
    }
}
