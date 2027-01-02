import InventarioCore
import Observation

/// The rows that a question to the server has found so far. It outlives the views of a list, so a way back shows the
/// list as it was.
@Observable
final class Pages<Row: Identifiable & Equatable & Sendable, Query: Equatable & Sendable> where Row.ID: Sendable {
    /// Gives one page of what a query finds. The first page has the number 1, and the last value is its size.
    typealias Source = @Sendable (Query, _ page: Int, _ size: Int) async throws -> Page<Row>

    /// Nil before the first answer.
    private(set) var rows: [Row]?
    /// How many rows the query finds.
    private(set) var total: Int?
    private(set) var hasMore = false
    private(set) var isLoading = false
    private(set) var failure: Failure?
    /// Why the next page is missing. The rows before it stay.
    private(set) var nextFailure: Failure?
    /// The query that the rows belong to.
    private(set) var query: Query?
    /// The last query that the server was asked for, and how many of its pages. The answer can still be on its way, or
    /// have failed.
    @ObservationIgnored private(set) var asked: (query: Query, pages: Int)?

    /// When one of these rows comes into sight, the next page is due.
    @ObservationIgnored private(set) var tail: Set<Row.ID> = []
    /// How many pages are loaded.
    @ObservationIgnored private(set) var count: Int
    /// Counts the loads. Whatever an earlier one still does is out of date.
    @ObservationIgnored private(set) var turn = 0
    /// The turn whose next page is on its way.
    @ObservationIgnored private var turnOfMore: Int?
    /// Whether a load brings all rows at once, for a list that puts them into an order of its own. A list with more
    /// than `most` pages stays in parts.
    @ObservationIgnored var isWhole = false
    /// Whether the next page was due and has not come. The rows in sight do not ask for it a second time, so the next
    /// load brings it along.
    @ObservationIgnored private var needsMore = false
    @ObservationIgnored private let bundle: Int
    @ObservationIgnored private let source: Source

    /// How many rows before the end the next page is asked for.
    private static var margin: Int { 10 }
    /// The pages of a whole list, which are 1,980 rows.
    private static var most: Int { 66 }
    /// How many requests a whole list has under way.
    private static var together: Int { 4 }

    /// Whether the last load has brought all rows at once, and not too many for an order of their own. The pages that
    /// come later do not change it, or the list would turn around under the person.
    private(set) var isComplete = false
    /// Whether the last load was one for a whole list.
    @ObservationIgnored private var hasTriedWhole = false
    /// Whether the list has to load again to be whole.
    var isPartly: Bool { isWhole && !isComplete && !hasTriedWhole }

    /// `count` is how much of the list was there before the app has left the memory. A long list that loads again asks
    /// for `bundle` of its pages at once.
    init(count: Int = 1, bundle: Int = 1, from source: @escaping Source) {
        self.count = count
        self.bundle = bundle
        self.source = source
    }

    /// How many pages of `query` belong on the screen: as many as there were, and one of a query that is new.
    func pages(of query: Query) -> Int {
        if query == self.query { return count + (needsMore ? 1 : 0) }
        guard let asked else { return count }
        return query == asked.query ? asked.pages : 1
    }

    /// Loads a query from its start, and the same query as far as it was. The rows stay until the new ones are there.
    /// Returns whether they are.
    func load(_ next: Query) async -> Bool {
        let wanted = isWhole ? max(pages(of: next), Self.most) : pages(of: next)
        asked = (next, pages(of: next))
        turn += 1
        let own = turn
        isLoading = true
        (failure, nextFailure) = (nil, nil)
        let isLoaded = await loadRows(next, pages: wanted, turn: own)
        // A canceled load ends after the one that has taken its place began.
        guard own == turn else { return false }
        isLoading = false
        return isLoaded
    }

    private func loadRows(_ next: Query, pages wanted: Int, turn own: Int) async -> Bool {
        let size = wanted > 1 ? bundle : 1
        do {
            var fresh: [Row] = []
            var number = 0
            var page = Page<Row>(entries: [], hasMore: true)
            repeat {
                // The first answer says how many rows there are. After it, several pages can come at the same time.
                let last = min(wanted, ((page.total ?? 1) - 1) / PageSize.scrolled + 1)
                let missing = ((number + 1)...(number + Self.together)).filter { ($0 - 1) * size < last }
                let part = try await pages(isWhole && number > 0 ? missing : [], orAtLeast: number + 1, of: next, size)
                guard own == turn, !Task.isCancelled else { return false }
                fresh += part.flatMap(\.entries)
                number += part.count
                page = part.last ?? page
            } while page.hasMore && number * size < wanted
            count = number * size
            query = next
            hasTriedWhole = isWhole
            // A list that the person has scrolled past the limit loads again to its end, and stays in one piece.
            isComplete = !page.hasMore && fresh.count <= Self.most * PageSize.scrolled
            show(fresh, page)
            return true
        } catch {
            if own == turn { failure = error as? Failure }
            return false
        }
    }

    /// Some pages at the same time, in their order. Without numbers it is the page `first` alone.
    private func pages(
        _ numbers: [Int], orAtLeast first: Int, of query: Query, _ size: Int
    ) async throws -> [Page<Row>] {
        guard numbers.count > 1 else { return [try await source(query, first, size * PageSize.scrolled)] }
        return try await withThrowingTaskGroup(of: (Int, Page<Row>).self) { [source] group in
            for number in numbers {
                group.addTask { (number, try await source(query, number, size * PageSize.scrolled)) }
            }
            var found: [Int: Page<Row>] = [:]
            for try await (number, page) in group { found[number] = page }
            return numbers.compactMap { found[$0] }
        }
    }

    /// Loads the next page, if there is one and nothing else is on its way. Returns its rows, or nil when there are no
    /// new ones.
    @discardableResult
    func loadMore() async -> [Row]? {
        let own = turn
        guard let query, !isLoading, turnOfMore != own, hasMore else { return nil }
        turnOfMore = own
        defer { if turnOfMore == own { turnOfMore = nil } }
        (nextFailure, needsMore) = (nil, true)
        do {
            // The rows that a page brings can end the task that asked for the next one, and nobody would ask again.
            let work = Task { [source, number = count + 1] in try await source(query, number, PageSize.scrolled) }
            let page = try await work.value
            guard own == turn else { return nil }
            count += 1
            show((rows ?? []) + page.entries, page)
            return page.entries
        } catch {
            if own == turn { nextFailure = error as? Failure }
            return nil
        }
    }

    /// A row can move to another page between two requests, and then it comes twice.
    private func show(_ found: [Row], _ page: Page<Row>) {
        var known: Set<Row.ID> = []
        let rows = found.filter { known.insert($0.id).inserted }
        tail = page.hasMore ? Set(rows.suffix(Self.margin).map(\.id)) : []
        if rows != self.rows { self.rows = rows }
        hasMore = page.hasMore
        total = page.total
        needsMore = false
    }
}

/// Loads a list when its query or the version of the workspace changes, and never twice for the same.
final class ListCourse<Query: Hashable & Sendable> {
    /// Two of them are the same when nothing has to be loaded.
    struct Request: Hashable {
        let query: Query
        /// The version of the workspace.
        let version: Int
    }

    /// What the rows are the answer to.
    private var read: Request?
    /// The version that the last load was for.
    private var version: Int?
    private let clock: any Clock<Duration>

    init(clock: any Clock<Duration> = ContinuousClock()) {
        self.clock = clock
    }

    /// A page that another one has covered comes back as it was, unless `again` is true. `isTyped` says that the person
    /// is typing the query. Then the load waits until they stop. A chosen filter shows at once.
    func load(_ request: Request, again: Bool, isTyped: Bool, _ load: (Query) async -> Void) async {
        guard request != read || again else { return }
        if isTyped { guard (try? await clock.sleep(for: .milliseconds(250))) != nil else { return } }
        // A load that is canceled halfway can already have changed the rows.
        read = nil
        version = request.version
        await load(request.query)
        if !Task.isCancelled { read = request }
    }

    /// Waits until the rows are those of this version or of a later one, so that the sign of a pull goes away with the
    /// old rows.
    func finish(_ version: Int, isLoading: () -> Bool) async {
        while (self.version ?? -1) < version || isLoading() {
            guard (try? await Task.sleep(for: .milliseconds(50))) != nil else { return }
        }
    }
}
