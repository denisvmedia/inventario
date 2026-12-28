/// The files of an inventory. The addresses of the content come from the server, with a signature.
enum Files {
    static let one = APIOperation(.get, "/g/{groupSlug}/files/{fileID}")
    static let original = APIOperation(.get, "/files/download/files/{fileID}")
    static let thumbnail = APIOperation(.get, "/files/download/thumbnails/{fileID}/{size}")
    static let removeLink = APIOperation(.delete, "/g/{groupSlug}/files/{fileID}/links/{linkID}")
    static let trash = APIOperation(.delete, "/g/{groupSlug}/files/{fileID}")
    static let changeSeveral = APIOperation(.post, "/g/{groupSlug}/files/bulk-update")
    static let trashSeveral = APIOperation(.post, "/g/{groupSlug}/files/bulk-delete")
}
