/// The settings of one inventory, and the ways out of it.
enum InventorySettings {
    static let update = APIOperation(.patch, "/groups/{groupID}")
    static let hideSections = APIOperation(.put, "/groups/{groupID}/hidden-sections")
    static let leave = APIOperation(.post, "/groups/{groupID}/leave")
    static let delete = APIOperation(.delete, "/groups/{groupID}")
    static let storage = APIOperation(.get, "/g/{groupSlug}/storage-usage")
}

enum Members {
    static let list = APIOperation(.get, "/groups/{groupID}/members")
    static let changeRole = APIOperation(.patch, "/groups/{groupID}/members/{memberUserID}")
    static let remove = APIOperation(.delete, "/groups/{groupID}/members/{memberUserID}")
}

/// The invitations of an inventory, for those who manage its members.
enum SentInvitations {
    static let list = APIOperation(.get, "/groups/{groupID}/invites")
    static let create = APIOperation(.post, "/groups/{groupID}/invites")
    static let sendAgain = APIOperation(.post, "/groups/{groupID}/invites/{inviteID}/resend")
    static let withdraw = APIOperation(.delete, "/groups/{groupID}/invites/{inviteID}")
}

/// What the server writes to the person about.
enum EmailChoices {
    static let read = APIOperation(.get, "/g/{groupSlug}/settings")
    static let change = APIOperation(.patch, "/g/{groupSlug}/settings/{field}")
}

enum CollectionTypes {
    static let read = APIOperation(.get, "/groups/{groupID}/collection-set")
    static let add = APIOperation(.post, "/groups/{groupID}/collection-set")
    static let remove = APIOperation(.delete, "/groups/{groupID}/collection-set")
}

/// The work of the server for an inventory that has failed.
enum FailedJobs {
    static let list = APIOperation(.get, "/g/{groupSlug}/failed-jobs")
    static let retry = APIOperation(.post, "/g/{groupSlug}/failed-jobs/{jobType}/{jobID}/retry")
}
