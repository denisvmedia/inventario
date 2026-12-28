import Foundation
import Synchronization

/// The account of the person on a `StubInventario`: the profile, the second step, the devices, the tokens and the
/// copies of the data.
final class StubAccount: Sendable {
    private struct State {
        var name = "Made-up Person"
        var inventory: String?
        var photo: Data?
        var hasSecondStep = false
        var hasPassword = true
        /// Their numbers. The app is signed in on the first one.
        var devices = [1, 2, 3]
        var tokens: [String] = []
        /// How often the app has asked for the copies since the last one was requested. Nil without a copy.
        var looks: Int?
    }

    static let archive = Data("A made-up archive".utf8)
    static let backupCodes = ["k7mq-2xwd", "p4ht-9rvb", "c8nz-6yfs", "w3jg-5dqk", "t9bx-7hmc", "f2vr-4zpn"]
    private static let key = "JBSWY3DPEHPK3PXPJBSWY3DPEHPK3PXP"
    private static let phone = "Inventario/0.1.0 (iPhone; iOS 27.2)"
    private static let agents = [
        1: phone,
        2: "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 Chrome/143.0.0.0 Safari/537.36",
        3: "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 Version/26.2 Safari/605.1.15"
    ]

    private let state = Mutex(State())
    let linked = Mutex(false)

    /// Makes it the account of a person who signs in with a provider. The second step is on.
    func loseThePassword() {
        state.withLock { ($0.hasPassword, $0.hasSecondStep) = (false, true) }
    }

    /// Nil for a request about something else.
    func answer(_ request: StubServer.Request, _ body: [String: Any]) -> Reply? {
        let path = String(request.target.prefix { $0 != "?" }.dropFirst("/api/v1".count))
        return state.withLock { state in
            switch path.split(separator: "/").first {
            case "auth" where path == "/auth/change-password": Self.newPassword(body, &state)
            case "auth" where path.hasPrefix("/auth/mfa/"): Self.secondStep(path, body, &state)
            case "auth" where path == "/auth/me/avatar": Self.photo(request, &state)
            case "auth" where path == "/auth/me": Self.person(request.method, body, &state)
            case "users": Self.lists(request, path, body, &state)
            case "data-exports": .whole(200, Self.archive)
            case "feedback": .status(202, #"{"status": "sent"}"#)
            default: nil
            }
        }
    }

    private static func person(_ method: String, _ body: [String: Any], _ state: inout State) -> Reply {
        if method == "DELETE", !state.hasPassword {
            // As if another device had set one a moment ago.
            state.hasPassword = true
            return .status(400, "Password is required")
        }
        if method == "DELETE" {
            return body["password"] as? String == StubInventario.password
                ? .status(204) : .status(422, #"{"errors": [{"code": "auth.delete.invalid_password"}]}"#)
        }
        if let name = body["name"] as? String { state.name = name }
        if let inventory = body["default_group_id"] as? String { state.inventory = inventory }
        let inventory = state.inventory.map { "\"\($0)\"" } ?? "null"
        return .json(
            """
            {"id": "user", "name": "\(state.name)", "email": "\(StubInventario.email)",
             "has_password": \(state.hasPassword), "default_group_id": \(inventory),
             "avatar_path": "\(state.photo == nil ? "" : "photo")"}
            """
        )
    }

    private static func photo(_ request: StubServer.Request, _ state: inout State) -> Reply {
        switch request.method {
        case "POST": state.photo = part(of: request.body)
        case "DELETE": state.photo = nil
        default: return state.photo.map { .whole(200, $0) } ?? .status(404)
        }
        return .status(204)
    }

    private static func newPassword(_ body: [String: Any], _ state: inout State) -> Reply {
        guard !state.hasPassword || body["current_password"] as? String == StubInventario.password else {
            return .status(422, "Invalid current password")
        }
        guard body["new_password"] as? String != StubInventario.commonPassword else {
            return .status(400, #"{"errors": [{"code": "validation_password_common"}]}"#)
        }
        state.hasPassword = true
        return .json(#"{"message": "Changed"}"#)
    }

    private static func secondStep(_ path: String, _ body: [String: Any], _ state: inout State) -> Reply? {
        let isRight = (body["code"] ?? body["totp_code"]) as? String == StubInventario.code
        let codes = backupCodes.map { "\"\($0)\"" }.joined(separator: ",")
        switch path {
        case "/auth/mfa/status":
            return .json(
                state.hasSecondStep ? #"{"state": "active", "backup_codes_remaining": 6}"# : #"{"state": "disabled"}"#
            )
        case "/auth/mfa/setup":
            return .json(#"{"secret": "\#(key)", "qr_code_url": "otpauth://totp/Inventario:person?secret=\#(key)"}"#)
        case "/auth/mfa/verify", "/auth/mfa/regenerate-backup-codes":
            guard isRight else { return .status(422, "Invalid code") }
            state.hasSecondStep = true
            return .json(#"{"backup_codes": [\#(codes)]}"#)
        case "/auth/mfa/disable":
            guard isRight else { return .status(422, "Invalid code") }
            state.hasSecondStep = false
            return .status(204)
        default: return nil
        }
    }

    private static func lists(
        _ request: StubServer.Request, _ path: String, _ body: [String: Any], _ state: inout State
    ) -> Reply? {
        let id = path.split(separator: "/").dropFirst(3).first.map(String.init)
        switch (request.method, String(path.split(separator: "/").dropFirst(2).first ?? "")) {
        case ("GET", "sessions"):
            // The one of the app is the last in the answer.
            return .json(#"{"sessions": [\#(state.devices.reversed().map(device).joined(separator: ","))]}"#)
        case ("DELETE", "sessions"):
            state.devices.removeAll { id == nil ? $0 != 1 : "\($0)" == id }
            return .status(204)
        case ("GET", "login-history"): return .json(#"{"events": [\#(events.joined(separator: ","))]}"#)
        case ("GET", "api-tokens"): return .json(#"{"tokens": [\#(state.tokens.joined(separator: ","))]}"#)
        case ("POST", "api-tokens"):
            guard body["current_password"] as? String == StubInventario.password else {
                return .status(422, #"{"errors": [{"code": "api_token.invalid_password"}]}"#)
            }
            state.tokens.append(token(body, number: state.tokens.count + 1))
            return .status(201, #"{"token": {}, "secret": "inv_made-up-secret-of-a-token-0123456789"}"#)
        case ("DELETE", "api-tokens"):
            state.tokens.removeAll { $0.contains(#""id": "\#(id ?? "")""#) }
            return .status(204)
        case (let method, "data-exports"): return copies(method, path, &state)
        default: return nil
        }
    }

    /// The archive is ready at the third look.
    private static func copies(_ method: String, _ path: String, _ state: inout State) -> Reply {
        if path.hasSuffix("/download-url") { return .json(#"{"url": "/api/v1/data-exports/1?sig=made-up"}"#) }
        if method == "POST" {
            state.looks = 0
            return .status(202, "{}")
        }
        guard let looks = state.looks else { return .json(#"{"exports": []}"#) }
        state.looks = looks + 1
        let status = ["pending", "in_progress"].dropFirst(looks).first ?? "completed"
        return .json(
            """
            {"next_request_at": "2036-12-26T10:00:00Z", "exports": [
              {"id": "1", "status": "\(status)", "created_at": "2026-12-25T10:00:00Z", "item_count": 42,
               "size_bytes": \(status == "completed" ? archive.count : 0)}]}
            """
        )
    }

    private static func device(_ number: Int) -> String {
        """
        {"id": "\(number)", "user_agent": "\(agents[number] ?? "")", "is_current": \(number == 1),
         "created_at": "2026-12-2\(5 - number)T18:2\(number):00Z", "ip_address": "192.0.2.\(number)"}
        """
    }

    private static func token(_ body: [String: Any], number: Int) -> String {
        """
        {"id": "\(number)", "name": "\(body["name"] ?? "")", "scope": "\(body["scope"] ?? "")", "expired": false,
         "group_id": "\(body["group_id"] ?? "")", "expires_at": "\(body["expires_at"] ?? "")"}
        """
    }

    private static let events = ["ok", "mfa_required", "bad_password", "identity_linked", "ok", "mfa_admin_reset"]
        .enumerated().map { index, outcome in
            """
            {"id": "\(index)", "outcome": "\(outcome)", "created_at": "2026-12-2\(5 - index / 2)T0\(9 - index):15:00Z",
             "user_agent": "\(agents[index % 3 + 1] ?? "")", "ip_address": "192.0.2.\(index)"}
            """
        }

    /// The file in the only part of a form.
    private static func part(of form: Data) -> Data? {
        guard let start = form.firstRange(of: Data("\r\n\r\n".utf8)), let end = form.lastRange(of: Data("\r\n--".utf8)),
            start.upperBound < end.lowerBound
        else { return nil }
        return Data(form[start.upperBound..<end.lowerBound])
    }
}
