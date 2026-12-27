/// What changes the places of an inventory, and what is in them. `SharedLists` reads the places themselves.
enum Places {
    static let totals = APIOperation(.get, "/g/{groupSlug}/commodities/values")
    static let addLocation = APIOperation(.post, "/g/{groupSlug}/locations")
    static let changeLocation = APIOperation(.put, "/g/{groupSlug}/locations/{locationID}")
    static let deleteLocation = APIOperation(.delete, "/g/{groupSlug}/locations/{locationID}")
    static let addArea = APIOperation(.post, "/g/{groupSlug}/areas")
    static let changeArea = APIOperation(.put, "/g/{groupSlug}/areas/{areaID}")
    static let deleteArea = APIOperation(.delete, "/g/{groupSlug}/areas/{areaID}")
}
