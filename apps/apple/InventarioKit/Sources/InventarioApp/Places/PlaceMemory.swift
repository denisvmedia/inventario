import InventarioCore
import Observation

/// What the screens of the places ask the server for.
protocol PlaceService: Sendable {
    func placeTotals(in inventory: Inventory) async throws -> [String: PlaceTotal]
    func files(of kind: PlaceKind, _ id: String, in inventory: Inventory, page: Int) async throws -> Page<Attachment>
    func unlink(_ file: Attachment, from kind: PlaceKind, _ id: String, in inventory: Inventory) async throws
    func save(_ entry: LocationEntry, as id: Location.ID?, in inventory: Inventory) async throws
    func save(_ entry: AreaEntry, as id: Area.ID?, in inventory: Inventory) async throws
    func delete(_ kind: PlaceKind, _ id: String, in inventory: Inventory) async throws
}

extension Connection: PlaceService {}

/// What the screens of the places tell each other, and the item lists that have to know it.
@Observable
final class PlaceMemory {
    /// What is in the locations and areas, by their ids. The screens are complete without it.
    private(set) var totals: [String: PlaceTotal] = [:]
    /// The locations and areas that this device has deleted. They are in the lists of the workspace until these are
    /// loaded again, and an item list must not look for items in them any more.
    private(set) var deleted: Set<String> = []
    /// The version that the totals belong to.
    @ObservationIgnored private var version: Int?

    /// Loads the totals for a version of the workspace, unless they are here already. When that fails, the old ones
    /// stay.
    func loadTotals(_ workspace: Workspace, service: (any PlaceService)? = nil) async {
        let version = workspace.version
        guard version != self.version else { return }
        do {
            let totals = try await (service ?? workspace.connection).placeTotals(in: workspace.inventory)
            guard !Task.isCancelled else { return }
            self.version = version
            if totals != self.totals { self.totals = totals }
        } catch {
            if !Task.isCancelled, let failure = error as? Failure { workspace.missed(failure) }
        }
    }

    /// Notes a place that is no longer there, together with its areas.
    func delete(_ ids: some Sequence<String>) {
        deleted.formUnion(ids)
    }
}

extension Workspace {
    /// The places without those that this device has just deleted.
    var knownLocations: [Location] { locations.filter { !places.deleted.contains($0.id) } }

    func areas(in location: Location.ID) -> [Area] {
        areas.filter { $0.location == location && !places.deleted.contains($0.id) }
    }
}

extension ItemList {
    /// Drops the filter for a place that is no longer there. A list that was opened for this place keeps it, because it
    /// is about nothing else.
    func leave(_ places: Set<String>) {
        guard places.contains(query.area) || places.contains(query.location) else { return }
        change {
            if places.contains($0.area) { $0.area = "" }
            if places.contains($0.location) { $0.location = "" }
        }
    }
}
