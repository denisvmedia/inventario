/// A file on its way to the server, and what it is attached to there.
enum UploadCalls {
    static let send = APIOperation(.post, "/g/{groupSlug}/uploads/file")
    static let attach = APIOperation(.post, "/g/{groupSlug}/files/{fileID}/links")
    static let change = APIOperation(.put, "/g/{groupSlug}/files/{fileID}")
}
