import InventarioCore
import Observation

/// An answer from before a refresh, including a page that was still on its way, must not put restored rows back.
@Observable
final class TrashList {
    private(set) var rows: [TrashEntry] = []
    private(set) var failure: Failure?
    private(set) var hasMore = true
    private(set) var loading = false
    private var next = 1
    @ObservationIgnored private var request = 0

    func load(_ kind: TrashKind, in workspace: Workspace, reset: Bool = false) async {
        if reset {
            rows.removeAll()
            hasMore = true
            next = 1
        } else if loading || !hasMore {
            return
        }
        request += 1
        let start = request
        loading = true
        failure = nil
        defer { if start == request { loading = false } }
        do {
            let page = try await workspace.connection.trash(kind, in: workspace.inventory, page: next)
            guard request == start else { return }
            var known = Set(rows.map(\.id))
            rows += page.entries.filter { known.insert($0.id).inserted }
            hasMore = page.hasMore && !page.entries.isEmpty
            next += 1
        } catch {
            guard request == start, let reason = error as? Failure else { return }
            failure = reason
            workspace.missed(reason)
        }
    }
}
