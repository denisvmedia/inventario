/// The unfinished items of an inventory.
enum Drafts {
    static let create = APIOperation(.post, "/g/{groupSlug}/drafts")
    static let read = APIOperation(.get, "/g/{groupSlug}/drafts/{draftID}")
    static let save = APIOperation(.put, "/g/{groupSlug}/drafts/{draftID}")
    static let discard = APIOperation(.delete, "/g/{groupSlug}/drafts/{draftID}")
    /// Makes an item of a draft.
    static let promote = APIOperation(.post, "/g/{groupSlug}/drafts/{draftID}/promote")
}

/// Where items were bought.
enum Sellers {
    static let create = APIOperation(.post, "/g/{groupSlug}/sellers")
}
