/// The lists themselves are in SharedLists. The item form can also add a seller.
enum Organize {
    static let addTag = APIOperation(.post, "/g/{groupSlug}/tags")
    static let editTag = APIOperation(.patch, "/g/{groupSlug}/tags/{tagID}")
    static let deleteTag = APIOperation(.delete, "/g/{groupSlug}/tags/{tagID}")
    static let editSeller = APIOperation(.patch, "/g/{groupSlug}/sellers/{sellerID}")
    static let deleteSeller = APIOperation(.delete, "/g/{groupSlug}/sellers/{sellerID}")
    static let addType = APIOperation(.post, "/g/{groupSlug}/item-types")
    static let editType = APIOperation(.patch, "/g/{groupSlug}/item-types/{itemTypeID}")
    static let deleteType = APIOperation(.delete, "/g/{groupSlug}/item-types/{itemTypeID}")
    static let addField = APIOperation(.post, "/g/{groupSlug}/custom-fields")
    static let editField = APIOperation(.patch, "/g/{groupSlug}/custom-fields/{customFieldID}")
    static let deleteField = APIOperation(.delete, "/g/{groupSlug}/custom-fields/{customFieldID}")
    static let addView = APIOperation(.post, "/g/{groupSlug}/saved-views")
    static let editView = APIOperation(.patch, "/g/{groupSlug}/saved-views/{savedViewID}")
    static let deleteView = APIOperation(.delete, "/g/{groupSlug}/saved-views/{savedViewID}")
}
