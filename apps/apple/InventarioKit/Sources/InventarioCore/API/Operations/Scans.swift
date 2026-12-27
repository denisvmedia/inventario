/// What the server finds on photos and documents.
enum Scans {
    /// Tells what is on the files. The server keeps nothing of it.
    static let recognize = APIOperation(.post, "/g/{groupSlug}/commodities/scan")
    /// Lets the server make a draft for each product on files that it has.
    static let startReview = APIOperation(.post, "/g/{groupSlug}/intake/sessions")
}
