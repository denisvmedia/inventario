/// Archives and the jobs that read them.
enum BackupCalls {
    static let list = APIOperation(.get, "/g/{groupSlug}/exports")
    static let create = APIOperation(.post, "/g/{groupSlug}/exports")
    static let one = APIOperation(.get, "/g/{groupSlug}/exports/{id}")
    static let delete = APIOperation(.delete, "/g/{groupSlug}/exports/{id}")
    static let link = APIOperation(.get, "/g/{groupSlug}/exports/{id}/signed-url")
    static let history = APIOperation(.get, "/g/{groupSlug}/exports/{id}/restores")
    static let restore = APIOperation(.post, "/g/{groupSlug}/exports/{id}/restores")
    static let upload = APIOperation(.post, "/g/{groupSlug}/uploads/restores")
    static let register = APIOperation(.post, "/g/{groupSlug}/exports/import")
}

enum TrashCalls {
    static let items = APIOperation(.get, "/g/{groupSlug}/trash/commodities")
    static let files = APIOperation(.get, "/g/{groupSlug}/trash/files")
    static let restoreItems = APIOperation(.post, "/g/{groupSlug}/trash/commodities/restore")
    static let restoreFiles = APIOperation(.post, "/g/{groupSlug}/trash/files/restore")
    static let purgeItems = APIOperation(.post, "/g/{groupSlug}/trash/commodities/purge")
    static let purgeFiles = APIOperation(.post, "/g/{groupSlug}/trash/files/purge")
    static let empty = APIOperation(.delete, "/g/{groupSlug}/trash")
}
