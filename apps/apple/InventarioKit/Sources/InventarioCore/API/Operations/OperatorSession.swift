/// The session of an operator in the back office.
enum OperatorSession {
    static let login = APIOperation(.post, "/backoffice/auth/login")
    static let verify = APIOperation(.post, "/backoffice/auth/login/mfa")
    static let refresh = APIOperation(.post, "/backoffice/auth/refresh")
    static let logout = APIOperation(.post, "/backoffice/auth/logout")
    static let profile = APIOperation(.get, "/backoffice/auth/me")
}
