enum Route: Hashable {
    case items, item(id: String)

    var title: String {
        switch self {
        case .items: "items"
        case .item: "item"
        }
    }
}
