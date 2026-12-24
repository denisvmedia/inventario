/// The server keeps its operators apart from the users of the inventories, with a sign-in of their own.
public enum Plane: String, CaseIterable, Sendable {
    case inventory, `operator`

    /// The name of the cookie with the refresh token.
    var cookie: String {
        switch self {
        case .inventory: "refresh_token"
        case .operator: "backoffice_refresh_token"
        }
    }

    var login: APIOperation { self == .inventory ? UserSession.login : OperatorSession.login }
    var verify: APIOperation { self == .inventory ? UserSession.verify : OperatorSession.verify }
    var refresh: APIOperation { self == .inventory ? UserSession.refresh : OperatorSession.refresh }
    var logout: APIOperation { self == .inventory ? UserSession.logout : OperatorSession.logout }
}
