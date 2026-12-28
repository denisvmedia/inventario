enum ProviderCalls {
    static let read = APIOperation(.get, "/groups/{groupID}/ai-vision")
    static let replace = APIOperation(.put, "/groups/{groupID}/ai-vision")
    static let test = APIOperation(.post, "/groups/{groupID}/ai-vision/test")
    static let documents = APIOperation(.get, "/groups/{groupID}/ai-vision/delivered-documents")
    static let scan = APIOperation(.put, "/groups/{groupID}/ai-vision/delivered-documents")
}

enum CurrencyCalls {
    static let history = APIOperation(.get, "/g/{groupSlug}/currency-migrations")
    static let preview = APIOperation(.post, "/g/{groupSlug}/currency-migrations/preview")
    static let convert = APIOperation(.post, "/g/{groupSlug}/currency-migrations")
}
