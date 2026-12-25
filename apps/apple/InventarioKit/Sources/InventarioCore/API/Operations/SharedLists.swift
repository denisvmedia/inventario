/// The lists of an inventory that most of its screens need.
enum SharedLists {
    static let locations = APIOperation(.get, "/g/{groupSlug}/locations")
    static let areas = APIOperation(.get, "/g/{groupSlug}/areas")
    static let itemTypes = APIOperation(.get, "/g/{groupSlug}/item-types")
    static let tags = APIOperation(.get, "/g/{groupSlug}/tags")
    static let sellers = APIOperation(.get, "/g/{groupSlug}/sellers")
    static let customFields = APIOperation(.get, "/g/{groupSlug}/custom-fields")
    static let savedViews = APIOperation(.get, "/g/{groupSlug}/saved-views")
    static let inbox = APIOperation(.get, "/g/{groupSlug}/inbox")
}
