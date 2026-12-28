/// What the server has found on files. The server calls it an intake session.
enum ScanReviews {
    static let read = APIOperation(.get, "/g/{groupSlug}/intake/sessions/{sessionID}")
    /// Changes one of the things that were found.
    static let choose = APIOperation(.patch, "/g/{groupSlug}/intake/sessions/{sessionID}/candidates/{candidateID}")
    /// Makes a draft of each thing that is chosen and has none.
    static let createDrafts = APIOperation(.post, "/g/{groupSlug}/intake/sessions/{sessionID}/drafts")
}
