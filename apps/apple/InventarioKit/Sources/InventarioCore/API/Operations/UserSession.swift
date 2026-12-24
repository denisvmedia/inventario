/// The session of a user of the inventories.
enum UserSession {
    static let login = APIOperation(.post, "/auth/login")
    static let verify = APIOperation(.post, "/auth/login/mfa")
    static let refresh = APIOperation(.post, "/auth/refresh")
    static let logout = APIOperation(.post, "/auth/logout")
}
