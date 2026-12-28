import Foundation

extension Connection {
    /// One page of what waits in an inventory. The first page has the number 1.
    public func inbox(of inventory: Inventory, _ reason: InboxReason, page: Int) async throws -> Page<InboxEntry> {
        var query = [
            URLQueryItem(name: "page", value: String(page)),
            URLQueryItem(name: "per_page", value: String(PageSize.scrolled))
        ]
        if reason != .all { query.append(URLQueryItem(name: "reason", value: reason.rawValue)) }
        let answer = try await api(SharedLists.inbox, inventory.slug, query: query)
        let total = answer["meta"][InboxEntry.MetaField.total].int ?? 0
        return Page(
            entries: try answer.rows().map(InboxEntry.init), hasMore: page * PageSize.scrolled < total, total: total
        )
    }

    /// Deletes a draft. Its files that nothing else has go to Trash. `Failure.conflict` when it has become an item.
    public func discard(draft id: ItemDraft.ID, in inventory: Inventory) async throws {
        do {
            _ = try await api(Drafts.discard, inventory.slug, id)
        } catch Failure.missing {
            // Somebody was faster, or the answer to an earlier try got lost.
        }
    }
}

// MARK: - The review of scanned files

extension Connection {
    public func review(_ id: ScanReview.ID, in inventory: Inventory) async throws -> ScanReview {
        try ScanReview(try await api(ScanReviews.read, inventory.slug, id))
    }

    /// Says whether a candidate becomes a draft, and returns what the server has then. `Failure.conflict` when it is a
    /// draft already.
    public func choose(
        _ candidate: ScanReview.Candidate.ID, _ isChosen: Bool, in review: ScanReview.ID, of inventory: Inventory
    ) async throws -> ScanReview.Candidate {
        let answer = try await api(
            ScanReviews.choose, inventory.slug, review, candidate,
            body: ["data": ["type": "intake_candidates", "attributes": ["selected": .flag(isChosen)]]]
        )
        return ScanReview.Candidate(answer["data"]["attributes"], id: candidate)
    }

    /// Makes the drafts that the person has chosen. The server makes them of what is chosen there at that moment, and
    /// the other members can change that. So this compares it first with `shown`, which the person has seen, and then
    /// looks which drafts have come out. `Failure.batchChanged` when one of the two is not what the person has seen.
    public func createDrafts(from shown: ScanReview, in inventory: Inventory) async throws -> ScanReview {
        let start = try current()
        let path = [inventory.slug, shown.id]
        let latest = try ScanReview(try await call(ScanReviews.read, path, as: start))
        guard latest.isSameChoice(as: shown) else { throw Failure.batchChanged }
        let result = try ScanReview(try await call(ScanReviews.createDrafts, path, as: start))
        guard result.hasDrafts(chosenIn: shown) else { throw Failure.batchChanged }
        return result
    }
}
