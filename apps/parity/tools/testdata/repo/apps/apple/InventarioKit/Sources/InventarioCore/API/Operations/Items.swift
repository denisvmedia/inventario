enum Items {
    static let list = APIOperation(.get, "/g/{groupSlug}/items")
    static let open = APIOperation(.get, "/g/{groupSlug}/items/{itemID}")
    static let create: APIOperation = APIOperation(.post, "/g/{groupSlug}/items")
    static let change = APIOperation(
        .patch,
        "/g/{groupSlug}/items/{itemID}"
    )
    static let delete = APIOperation(.delete, "/g/{groupSlug}/items/{itemID}")
}
