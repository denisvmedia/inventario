/// One item, and what belongs to it.
enum OneItem {
    static let read = APIOperation(.get, "/g/{groupSlug}/commodities/{commodityID}")
    static let events = APIOperation(.get, "/g/{groupSlug}/commodities/{commodityID}/events")
    static let files = APIOperation(.get, "/g/{groupSlug}/files")
    static let documents = APIOperation(.get, "/g/{groupSlug}/document-references")
    static let change = APIOperation(.put, "/g/{groupSlug}/commodities/{commodityID}")
    static let trash = APIOperation(.delete, "/g/{groupSlug}/commodities/{commodityID}")
    static let review = APIOperation(.patch, "/g/{groupSlug}/commodities/{commodityID}/draft")
    static let cover = APIOperation(.patch, "/g/{groupSlug}/commodities/{commodityID}/cover")
    static let linkDocument = APIOperation(.post, "/g/{groupSlug}/commodities/{commodityID}/document-references")
    static let removeDocument = APIOperation(
        .delete, "/g/{groupSlug}/commodities/{commodityID}/document-references/{referenceID}"
    )
}
