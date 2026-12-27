extension Connection {
    public func login(email: String, password: Secret) async throws -> SignInResult {
        try await signIn(plane.login, ["email": .text(email), "password": .text(password.value)])
    }

    /// Sends the code of the second step. `token` is the one of `SignInResult.needsCode`.
    public func verify(_ token: Secret, code: Secret, isBackup: Bool) async throws -> SignInResult {
        do {
            let field = isBackup ? "backup_code" : "totp_code"
            return try await signIn(plane.verify, ["mfa_token": .text(token.value), field: .text(code.value.trimmed)])
        } catch Failure.credentials {
            throw Failure.wrongCode
        }
    }
}
