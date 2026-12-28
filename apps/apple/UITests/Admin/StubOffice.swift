import Foundation

/// The back office of a server inside the test. Its operator is made up, and each password stands for one course of a
/// sign-in.
enum StubOffice {
    /// What an operator can meet. The raw value is the password, and it is the access token of the session, too.
    enum Course: String {
        case platformAdmin = "Platform1"
        /// The server has a problem when it is asked about the operator for the first time.
        case supportAgentLater = "Support1"
        /// A role that comes with a later version.
        case otherRole = "Other1"
        /// The server ends the session at the first request.
        case ended = "Ended1"
        case secondStep = "Second1"
        case noSecondStep = "None1"
    }

    static let email = "ops@example.org"
    static let code = "123456"
    static let backupCode = "abcd-efgh"
    static let path = "/api/v1/backoffice/auth"

    static func start() async throws -> StubServer {
        let questions = Watched(0)
        return try await StubServer { request in
            if request.target.hasPrefix("/api/v1/admin/tenants?") { return .json(#"{"data":[]}"#) }
            guard request.target.hasPrefix(path) else {
                return request.target == "/api/v1/feature-flags"
                    ? .json(#"{"public_scan": true, "plans": true}"#) : .status(404)
            }
            let body = (try? JSONSerialization.jsonObject(with: request.body)) as? [String: Any] ?? [:]
            switch request.target.dropFirst(path.count) {
            case "/login": return login(body)
            case "/login/mfa":
                let isRight = body["totp_code"] as? String == code || body["backup_code"] as? String == backupCode
                return isRight ? session(.platformAdmin) : .status(401, "Invalid code")
            case "/me":
                let question = questions.change { count in
                    count += 1
                    return count
                }
                return profile(for: request["Authorization"] ?? "", question: question)
            case "/logout": return .json(#"{"message": "Logged out"}"#)
            default: return .status(401, "Invalid refresh token")
            }
        }
    }

    private static func login(_ body: [String: Any]) -> Reply {
        guard body["email"] as? String == email, let course = Course(rawValue: body["password"] as? String ?? "") else {
            return .status(401, "Invalid credentials")
        }
        return switch course {
        case .secondStep: .json(#"{"mfa_required": true, "mfa_token": "token", "expires_in": 300}"#)
        case .noSecondStep:
            .status(501, #"{"mfa_required": true, "code": "backoffice.mfa_not_implemented", "email": "\#(email)"}"#)
        case .platformAdmin, .supportAgentLater, .otherRole, .ended: session(course)
        }
    }

    private static func session(_ course: Course) -> Reply {
        .json(
            """
            {"access_token": "\(course.rawValue)", "expires_in": 900, "token_type": "Bearer",
             "user": {"id": "op", "name": "Made-up Operator", "email": "\(email)", "role": "\(role(in: course))"}}
            """,
            headers: ["Set-Cookie: backoffice_refresh_token=refresh; Path=/api/v1/backoffice; HttpOnly"]
        )
    }

    private static func role(in course: Course) -> String {
        switch course {
        case .supportAgentLater: "support_agent"
        case .otherRole: "auditor"
        default: "platform_admin"
        }
    }

    private static func profile(for authorization: String, question: Int) -> Reply {
        let course = Course(rawValue: authorization.replacing("Bearer ", with: ""))
        if course == .supportAgentLater && question == 1 { return .status(503) }
        guard let course, course != .ended else { return .status(401, "Unauthorized") }
        return .json(
            """
            {"id": "op", "name": "Made-up Operator", "email": "\(email)", "role": "\(role(in: course))",
             "mfa_enforced": \(course == .platformAdmin), "last_login_at": "2026-12-24T10:15:00.123456Z"}
            """
        )
    }
}
