import Foundation
import InventarioCore
import Observation

/// The page of a location or an area: which part of it is in sight, and what each part has loaded.
@Observable
final class PlacePage {
    enum Part: String, Codable, CaseIterable {
        case items, areas, files
    }

    /// What the page shows again after the app has left the memory.
    nonisolated struct Kept: Codable {
        var part: Part
        /// What the list of items has kept.
        var items: String?
    }

    let kind: PlaceKind
    let id: String
    var part = Part.items {
        didSet { if part != .items { isSearching = false } }
    }
    let list: ItemList
    let files: PlaceFiles
    let attaching = Attaching()
    /// Whether the search field is in the place of the parts.
    var isSearching = false
    /// Whether the place has been in the lists of the workspace while the page was there.
    @ObservationIgnored private var wasThere = false
    /// The version whose lists say for sure whether there is such a place.
    private var asked: Int?

    init(
        _ kind: PlaceKind, _ id: String, kept text: String?, in workspace: Workspace,
        items: (any ItemService)? = nil, places: (any PlaceService)? = nil
    ) {
        self.kind = kind
        self.id = id
        let kept = text.flatMap { try? JSONDecoder().decode(Kept.self, from: Data($0.utf8)) }
        list = ItemList(
            CatalogQuery { if kind == .area { $0.area = id } else { $0.location = id } },
            kept: ItemList.kept(kept?.items), in: workspace.inventory, service: items ?? workspace.connection,
            places: { workspace.placeOrder }
        )
        files = PlaceFiles(kind, id, in: workspace, service: places)
        if let part = kept?.part, parts.contains(part) { self.part = part }
        isSearching = part == .items && !list.query.search.isEmpty
    }

    /// An area has no areas in it.
    var parts: [Part] { kind == .area ? [.items, .files] : Part.allCases }

    func endSearch() {
        list.change { $0.search = "" }
        isSearching = false
    }

    // MARK: - Whether the place exists

    enum Presence: Equatable {
        case here(PlaceLook)
        case loading
        case failed(Failure)
        case gone
    }

    func presence(in workspace: Workspace) -> Presence {
        if workspace.places.deleted.contains(id) { return .gone }
        if let look = workspace.look(of: kind, id) { return .here(look) }
        if let failure = workspace.placesFailure { return .failed(failure) }
        if let asked, workspace.placesVersion >= asked { return .gone }
        return .loading
    }

    /// A link can lead to a place that is newer than the lists. So they load once more before the page says that there
    /// is no such place.
    func check(_ workspace: Workspace) {
        if workspace.look(of: kind, id) != nil {
            wasThere = true
        } else if workspace.hasLoadedPlaces, asked == nil {
            asked = wasThere ? workspace.placesVersion : workspace.version + 1
            if !wasThere { workspace.reload() }
        }
    }
}

extension PlacePage: KeptPage {
    var kept: String? {
        (try? JSONEncoder().encode(Kept(part: part, items: list.kept))).flatMap { String(bytes: $0, encoding: .utf8) }
    }
}

extension Workspace {
    /// Nil for a place that the lists do not have.
    func look(of kind: PlaceKind, _ id: String) -> PlaceLook? {
        switch kind {
        case .area: areas.first { $0.id == id }.map { PlaceLook($0, in: self) }
        case .location: locations.first { $0.id == id }.map { PlaceLook($0, in: self) }
        }
    }
}
