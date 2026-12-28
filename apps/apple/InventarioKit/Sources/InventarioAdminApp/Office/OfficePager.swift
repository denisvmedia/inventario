import Foundation
import InventarioCore
import Observation

/// Keep all the pages the person reached. Returning from a change replaces them together, never briefly
/// shortening the list to a single page. A late reply for another search cannot replace the current one.
@Observable
final class OfficePager {
    struct Query: Equatable {
        let list: OfficeList
        var search = ""
        var filter = ""
        var excluding: Set<String> = []
    }

    private var loaded: Query?
    private var generation = 0
    private(set) var entries: [OfficeRow] = []
    private(set) var pages = 0
    private(set) var more = false
    private(set) var busy = true
    private(set) var failure: Failure?

    func load(_ query: Query, next: Bool = false, fetch: (Int) async throws -> Page<OfficeRow>) async {
        let changed = loaded != query
        if next && (changed || busy || !more) { return }
        generation += 1
        let request = generation
        busy = true
        failure = nil
        if changed {
            pages = 0
            more = false
            entries = []
            loaded = query
        }
        defer { if generation == request { busy = false } }
        do {
            if changed && !query.search.isEmpty {
                try await Task.sleep(for: .milliseconds(250))
                guard generation == request else { return }
            }
            var results = next ? entries : []
            var seen = Set(results.map(\.id))
            var page = next ? pages + 1 : 1
            while true {
                let part = try await fetch(page)
                try Task.checkCancellation()
                guard generation == request else { return }
                results += part.entries.filter { !query.excluding.contains($0.id) && seen.insert($0.id).inserted }
                if !part.hasMore || page >= pages {
                    entries = results
                    pages = page
                    more = part.hasMore
                    break
                }
                page += 1
            }
        } catch {
            if generation == request { failure = error as? Failure }
        }
    }
}
