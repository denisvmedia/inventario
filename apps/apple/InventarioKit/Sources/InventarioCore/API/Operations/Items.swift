/// The items of an inventory.
enum Items {
    static let list = APIOperation(.get, "/g/{groupSlug}/commodities")
    static let loanCounts = APIOperation(.get, "/g/{groupSlug}/loans/counts")
    static let serviceCounts = APIOperation(.get, "/g/{groupSlug}/services/counts")
}
