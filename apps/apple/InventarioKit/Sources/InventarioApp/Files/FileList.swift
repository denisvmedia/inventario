import Foundation
import InventarioCore
import Observation

/// What the list of all files asks the server for.
protocol FileListService: Sendable {
    func files(in inventory: Inventory, _ query: FileQuery, page: Int, size: Int) async throws -> Page<Attachment>
    func fileTags(of inventory: Inventory) async throws -> [ItemTag]
}

extension Connection: FileListService {}

/// The files of an inventory: what the person looks for, what came back, and what they have selected.
@Observable
final class FileList {
    /// What the list shows again after the app has left the memory.
    nonisolated struct Kept: Codable {
        var query: FileQuery
        var pages = 1
        /// The first file in sight.
        var file: Attachment.ID?
        var selected: Set<Attachment.ID> = []
    }

    /// A long list that loads again asks for this many of its pages at once.
    private static let bundle = 3
    /// A list that was longer than this starts at its top after the app has left the memory.
    private static let longest = 7 * bundle

    let pages: Pages<Attachment, FileQuery>
    let selection: Selection
    private(set) var query: FileQuery
    /// The tags that files have. Without them the person can only take a chosen one away.
    private(set) var tags: [ItemTag] = []
    private(set) var beginnings = 0
    private(set) var returns = 0
    @ObservationIgnored let place = ListPlace()
    /// How far the row of filters has moved to the side.
    @ObservationIgnored var chipOffset: CGFloat = 0
    @ObservationIgnored private let course: ListCourse<FileQuery>
    @ObservationIgnored private let inventory: Inventory
    @ObservationIgnored private let service: any FileListService

    typealias Request = ListCourse<FileQuery>.Request

    init(
        kept: Kept? = nil, in inventory: Inventory, service: any FileListService,
        clock: any Clock<Duration> = ContinuousClock()
    ) {
        self.inventory = inventory
        self.service = service
        let isShort = kept?.pages ?? 1 <= Self.longest
        pages = Pages(count: isShort ? kept?.pages ?? 1 : 1, bundle: Self.bundle) {
            try await service.files(in: inventory, $0, page: $1, size: $2)
        }
        query = kept?.query ?? FileQuery()
        selection = Selection(kept?.selected ?? [])
        course = ListCourse(clock: clock)
        if isShort { place.awaited = kept?.file }
    }

    /// Whether the person has chosen something that narrows the list.
    var isFiltered: Bool { query.filterCount > 0 }
    var isNarrowed: Bool { isFiltered || !query.search.isEmpty }

    /// Another question has other files, so nothing stays selected.
    func search(_ next: FileQuery) {
        guard next != query else { return }
        query = next
        selection.choose([])
        place.awaited = nil
        place.hold(nil)
        beginnings += 1
    }

    func change(_ change: (inout FileQuery) -> Void) {
        var next = query
        change(&next)
        search(next)
    }

    // MARK: - Loading

    /// Loads the list, unless it is here already: a page that another one has covered comes back as it was.
    func load(_ request: Request) async {
        let isTyped = pages.asked.map { $0.query.search != request.query.search } ?? false
        await course.load(request, again: pages.failure != nil, isTyped: isTyped) { [pages, selection] in
            if await pages.load($0) { selection.keep(only: Set(pages.rows?.map(\.id) ?? [])) }
        }
    }

    /// Waits until the rows are those of this version or of a later one, so that the sign of a pull goes away with the
    /// old rows.
    func finish(_ version: Int) async {
        await course.finish(version) { pages.isLoading }
    }

    /// Loads more pages until none of the rows in sight is near the end.
    func loadMore() async {
        while !place.sight.shown.isDisjoint(with: pages.tail) {
            guard await pages.loadMore() != nil else { return }
        }
    }

    /// Tags that cannot be loaded stay as they were.
    func loadTags() async {
        if let tags = try? await service.fileTags(of: inventory), tags != self.tags { self.tags = tags }
    }

    // MARK: - The tab

    /// A tap on the open tab ends the selection, then clears the list, and the next one leads to its top.
    func returnToStart() {
        if selection.isActive {
            selection.end()
        } else if isNarrowed {
            search(FileQuery())
        } else {
            goToTop()
        }
    }

    func goToTop() { returns += 1 }

    /// The selected files in the order of the list.
    var selected: [Attachment] { (pages.rows ?? []).filter { selection.ids.contains($0.id) } }
}

extension FileList: PlacedList {
    var rows: [Attachment]? { pages.rows }
    var answered: FileQuery? { pages.query }
}

extension FileList: KeptPage {
    var kept: String? {
        let kept = Kept(
            query: query, pages: pages.pages(of: query), file: place.first(of: pages.rows ?? []),
            selected: selection.ids
        )
        return (try? JSONEncoder().encode(kept)).flatMap { String(bytes: $0, encoding: .utf8) }
    }

    static func kept(_ text: String?) -> Kept? {
        text.flatMap { try? JSONDecoder().decode(Kept.self, from: Data($0.utf8)) }
    }
}
