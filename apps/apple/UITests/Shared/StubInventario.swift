import Foundation

/// An Inventario server inside the test. Its people are made up, and each password stands for one course of a sign-in.
enum StubInventario {
    static let email = "person@example.org"
    /// Signs in at once.
    static let password = "Password1"
    /// Leads to the second step.
    static let passwordWithSecondStep = "Password2"
    /// Too easy for a new account.
    static let commonPassword = "Password123"
    static let code = "123456"
    static let backupCode = "abcd-efgh"
    static let invitation = "stub-invitation-0123456789"

    /// `delay` is the time that each answer takes.
    static func start(delay: Duration = .zero) async throws -> StubServer {
        try await StubServer { request in
            try? await Task.sleep(for: delay)
            return answer(request)
        }
    }

    private static func answer(_ request: StubServer.Request) -> Reply {
        let body = (try? JSONSerialization.jsonObject(with: request.body)) as? [String: Any] ?? [:]
        switch request.target {
        case "/api/v1/feature-flags": return .json(#"{"public_scan": true, "plans": true}"#)
        case "/api/v1/auth/login":
            switch body["password"] as? String {
            case password: return session
            case passwordWithSecondStep: return .json(#"{"mfa_required": true, "mfa_token": "token"}"#)
            default: return .status(401, "Invalid credentials")
            }
        case "/api/v1/auth/login/mfa":
            let isRight = body["totp_code"] as? String == code || body["backup_code"] as? String == backupCode
            return isRight ? session : .status(401, "Invalid code")
        case "/api/v1/auth/logout": return .status(204)
        case "/api/v1/register": return newAccount(body)
        case "/api/v1/forgot-password": return .json(#"{"message": "Sent"}"#)
        default: return .status(404)
        }
    }

    /// The name of the person says what the account waits for.
    private static func newAccount(_ body: [String: Any]) -> Reply {
        guard body["password"] as? String != commonPassword else {
            return .status(400, #"{"errors": [{"code": "validation_password_common"}]}"#)
        }
        return .json(#"{"status": "\#(body["name"] ?? "")"}"#)
    }

    private static let session = Reply.json(
        """
        {"access_token": "access", "csrf_token": "csrf", "expires_in": 900, "token_type": "Bearer",
         "user": {"id": "user", "name": "Made-up Person", "email": "\(email)"}}
        """,
        headers: ["Set-Cookie: refresh_token=refresh; Path=/api/v1/auth; HttpOnly"]
    )
}
