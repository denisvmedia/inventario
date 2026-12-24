/// The lists of the activity screen. The raw value is the path of the list on the server.
public enum Activity: String, CaseIterable, Sendable {
    case upcoming, loans, services, maintenance, warranties

    /// The parts a list has, with the usual one first. An empty value is the whole list.
    public var filters: [String] {
        switch self {
        case .upcoming: ["30", "60", "90"]
        case .loans: ["open", "overdue", "returned"]
        case .services: ["open", "overdue", "completed"]
        case .maintenance: [""]
        case .warranties: [WarrantyState.expiring, .active, .expired].map(\.rawValue)
        }
    }
}

public enum WarrantyState: String, CaseIterable, Sendable {
    case active, expiring, expired
}
