/// The items of an inventory.
enum Items {
    static let list = APIOperation(.get, "/g/{groupSlug}/commodities")
    static let loanCounts = APIOperation(.get, "/g/{groupSlug}/loans/counts")
    static let serviceCounts = APIOperation(.get, "/g/{groupSlug}/services/counts")
    static let moveSeveral = APIOperation(.post, "/g/{groupSlug}/commodities/bulk-move")
    static let moveToInventory = APIOperation(.post, "/g/{groupSlug}/commodities/bulk-move-to-group")
    static let changeSeveral = APIOperation(.post, "/g/{groupSlug}/commodities/bulk-update")
    static let trashSeveral = APIOperation(.post, "/g/{groupSlug}/commodities/bulk-delete")
}
