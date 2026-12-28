import InventarioCore
import Observation

/// The photos and documents of a place, as far as they are loaded.
@Observable
final class PlaceFiles {
    let kind: PlaceKind
    let id: String
    /// What a person does with one of them.
    let acts: FileActs
    private let pages: Pages<Attachment, All>
    @ObservationIgnored private let course = ListCourse<All>()
    @ObservationIgnored private let workspace: Workspace

    /// A place has one list of files.
    private nonisolated struct All: Hashable {}

    init(_ kind: PlaceKind, _ id: String, in workspace: Workspace, service: (any PlaceService)? = nil) {
        self.kind = kind
        self.id = id
        self.workspace = workspace
        let (service, inventory) = (service ?? workspace.connection, workspace.inventory)
        pages = Pages { _, page, _ in try await service.files(of: kind, id, in: inventory, page: page) }
        acts = FileActs(in: workspace) { try await service.unlink($0, from: kind, id, in: inventory) }
    }

    /// Nil before the first answer.
    var rows: [Attachment]? { pages.rows }
    var hasMore: Bool { pages.hasMore }
    var isLoading: Bool { pages.isLoading }
    var failure: Failure? { pages.failure }
    /// Why the next page is missing. The rows before it stay.
    var nextFailure: Failure? { pages.nextFailure }

    /// Loads the files for a version of the workspace, unless they are here already: as many pages as there were. The
    /// old ones stay until the new ones are there.
    func load(_ version: Int) async {
        let request = ListCourse<All>.Request(query: All(), version: version)
        await course.load(request, again: failure != nil, isTyped: false) { [pages] in _ = await pages.load($0) }
        if let failure { workspace.missed(failure) }
    }

    func loadMore() async {
        await pages.loadMore()
        if let nextFailure { workspace.missed(nextFailure) }
    }

    /// Whether the next page is due now that `row` is in sight.
    func isNearEnd(_ row: Attachment.ID) -> Bool { pages.tail.contains(row) }

    /// Waits until the files are those of this version, so that the sign of a pull goes away with the old ones.
    func finish(_ version: Int) async {
        await course.finish(version) { isLoading }
    }

    /// What else the file belongs to. That it belongs to this place is no news here.
    func others(of file: Attachment) -> [Attachment.Link] {
        file.owners.filter { $0.entityType != kind.rawValue || $0.entityId != id }
    }
}
