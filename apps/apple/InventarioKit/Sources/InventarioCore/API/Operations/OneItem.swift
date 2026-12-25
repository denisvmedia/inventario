/// One item, and what belongs to it.
enum OneItem {
    static let read = APIOperation(.get, "/g/{groupSlug}/commodities/{commodityID}")
    static let events = APIOperation(.get, "/g/{groupSlug}/commodities/{commodityID}/events")
    static let files = APIOperation(.get, "/g/{groupSlug}/files")
    static let documents = APIOperation(.get, "/g/{groupSlug}/document-references")
}
