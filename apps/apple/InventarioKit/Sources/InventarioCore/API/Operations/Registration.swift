/// What a person asks for who cannot sign in.
enum Registration {
    static let register = APIOperation(.post, "/register")
    static let forgotPassword = APIOperation(.post, "/forgot-password")
}
