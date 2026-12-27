import Foundation
import Synchronization

/// An Inventario server inside the test. Its people are made up, and each password stands for one course of a sign-in.
enum StubInventario {
    static let email = "person@example.org"
    /// Signs in at once a person who has one inventory, "Home".
    static let password = "Password1"
    /// Signs in a person who has two inventories, "Home" and "Office".
    static let passwordWithTwoInventories = "Password3"
    /// Signs in a person who has no inventory.
    static let passwordWithoutInventory = "Password4"
    /// Leads to the second step.
    static let passwordWithSecondStep = "Password2"
    /// Stands for the sign-in with a provider: the account has no password, and its second step is on.
    static let passwordOfAProvider = "Password7"
    /// Is refused only after `refuse()`.
    static let heldWrongPassword = "Password5"
    /// Too easy for a new account.
    static let commonPassword = "Password123"
    static let code = "123456"
    static let backupCode = "abcd-efgh"
    /// Leads to a new account, and to the inventory "Club".
    static let invitation = "stub-invitation-0123456789"
    /// A person whose registration takes as long as the test runs.
    static let patientPerson = "patient"

    private static let isRefusing = Mutex(false)

    /// Lets the answer to `heldWrongPassword` go.
    static func refuse() { isRefusing.withLock { $0 = true } }

    /// `delay` is the time that each answer takes. `offersProvider` adds a provider whose person has a second step.
    static func start(delay: Duration = .zero, offersProvider: Bool = false) async throws -> StubServer {
        isRefusing.withLock { $0 = false }
        let (world, account) = (World(), StubAccount())
        return try await StubServer { request in
            try? await Task.sleep(for: delay)
            if offersProvider, let answer = providerAnswer(request) { return answer }
            return await answer(request, in: world, account)
        }
    }

    private static func providerAnswer(_ request: StubServer.Request) -> Reply? {
        let path = "/api/v1/auth/oauth/mobile"
        switch request.target.split(separator: "?").first.map(String.init) {
        case "\(path)/providers":
            return .json(#"{"can_link": true, "providers": [{"name": "oidc", "display_name": "Sample ID"}]}"#)
        case "\(path)/oidc/start":
            // The provider and the return page of the server in one.
            let query = URLComponents(string: request.target)?.queryItems ?? []
            let state = query.first { $0.name == "state" }?.value ?? ""
            let back = "uk.vojt.denis.inventario:/oauth2redirect?state=\(state)&amp;grant=stub-grant"
            let page = "<!doctype html><title>Sample ID</title><h1><a href=\"\(back)\">Open Inventario</a></h1>"
            return .whole(200, Data(page.utf8), headers: ["Content-Type: text/html; charset=utf-8"])
        case "\(path)/exchange":
            return request.text.contains(#""grant":"stub-grant""#) ? secondStep : .status(401)
        default: return nil
        }
    }

    private static func answer(
        _ request: StubServer.Request, in world: World, _ account: StubAccount
    ) async -> Reply {
        let body = (try? JSONSerialization.jsonObject(with: request.body)) as? [String: Any] ?? [:]
        switch request.target {
        case "/api/v1/feature-flags": return .json(#"{"public_scan": true, "plans": true}"#)
        case "/api/v1/auth/login":
            if body["password"] as? String == passwordOfAProvider { account.loseThePassword() }
            return await signIn(body["password"] as? String, to: world)
        case "/api/v1/auth/login/mfa":
            let isRight = body["totp_code"] as? String == code || body["backup_code"] as? String == backupCode
            return isRight ? session(of: world, with: ["Home"]) : .status(401, "Invalid code")
        case "/api/v1/auth/logout": return .status(204)
        case "/api/v1/register": return await newAccount(body)
        case "/api/v1/forgot-password": return .json(#"{"message": "Sent"}"#)
        default:
            return account.answer(request, body) ?? answerInside(request, body, in: world)
                ?? inventoryAnswer(request, body, in: world)
        }
    }

    private static func signIn(_ secret: String?, to world: World) async -> Reply {
        while secret == heldWrongPassword, !isRefusing.withLock({ $0 }) {
            try? await Task.sleep(for: .milliseconds(50))
        }
        return switch secret {
        case password, passwordOfAProvider: session(of: world, with: ["Home"])
        case passwordWithTwoInventories: session(of: world, with: ["Home", "Office"])
        case passwordWithoutInventory: session(of: world, with: [])
        case passwordWithSecondStep: secondStep
        default: .status(401, "Invalid credentials")
        }
    }

    private static func inventoryAnswer(
        _ request: StubServer.Request, _ body: [String: Any], in world: World
    ) -> Reply {
        let path = request.target.prefix { $0 != "?" }
        switch (request.method, String(path)) {
        case ("GET", "/api/v1/groups") where world.fails(.list): return .status(500)
        case ("GET", "/api/v1/invites/\(invitation)") where world.fails(.invitation): return .status(500)
        case ("GET", "/api/v1/groups"):
            let groups = world.inventories.withLock { $0.map { group($0, in: world) } }
            return .json(#"{"data": [\#(groups.joined(separator: ","))], "meta": {"total_pages": 1}}"#)
        case ("POST", "/api/v1/groups"):
            let attributes = (body["data"] as? [String: Any])?["attributes"] as? [String: Any]
            let name = attributes?["name"] as? String ?? ""
            world.inventories.withLock { $0.append(name) }
            world.failures.withLock { _ = $0.insert(.list) }
            return .status(201, #"{"data": \#(group(name, in: world))}"#)
        case ("GET", "/api/v1/invites/\(invitation)"):
            return .json(#"{"data": {"attributes": {"group_name": "Club", "used": false, "expired": false}}}"#)
        case ("POST", "/api/v1/invites/\(invitation)/accept"):
            world.inventories.withLock { $0.append("Club") }
            return .status(201, #"{"data": {"attributes": {"group_id": "Club"}}}"#)
        default: return .status(404)
        }
    }

    /// The answer to a request about one inventory. Nil for the others.
    private static func answerInside(
        _ request: StubServer.Request, _ body: [String: Any], in world: World
    ) -> Reply? {
        let path = request.target.prefix { $0 != "?" }.split(separator: "/").map(String.init)
        guard path.count > 3, ["groups", "g"].contains(path[2]) else { return nil }
        let (name, rest) = (path[3], Array(path.dropFirst(4)))
        if let reply = world.household.answer(request.method, rest, body) { return reply }
        switch (request.method, rest.first) {
        case ("DELETE", nil), ("POST", "leave"):
            // The server has the same answer for a wrong name and for a wrong password.
            if rest.isEmpty, body["confirm_word"] as? String != name || body["password"] as? String != password {
                return .status(422, #"{"errors": [{"status": "Unprocessable Entity"}]}"#)
            }
            world.inventories.withLock { $0.removeAll { $0 == name } }
            return .status(204)
        case ("PUT", "hidden-sections"): return .json(#"{"data": \#(group(name, in: world))}"#)
        // Each other list of an inventory is empty.
        case ("GET", _): return .json(#"{"data": [], "meta": {}}"#)
        default: return nil
        }
    }

    private static let secondStep = Reply.json(#"{"mfa_required": true, "mfa_token": "token"}"#)

    /// The id of an inventory is its name.
    private static func group(_ name: String, in world: World) -> String {
        let hidden = world.household.hiddenSections.map { "\"\($0)\"" }.joined(separator: ",")
        return """
            {"id": "\(name)", "type": "groups", "attributes": {
              "name": "\(name)", "slug": "\(name.lowercased())", "group_currency": "EUR", "current_user_role": "owner",
              "hidden_sections": [\(hidden)]}}
            """
    }

    /// The name of the person says what the account waits for.
    private static func newAccount(_ body: [String: Any]) async -> Reply {
        guard body["password"] as? String != commonPassword else {
            return .status(400, #"{"errors": [{"code": "validation_password_common"}]}"#)
        }
        let name = body["name"] as? String ?? ""
        if name == patientPerson { try? await Task.sleep(for: .seconds(600)) }
        return .json(#"{"status": "\#(name)"}"#)
    }

    /// Signs in the person, who has `inventories` from now on.
    private static func session(of world: World, with inventories: [String]) -> Reply {
        world.inventories.withLock { $0 = inventories }
        return .json(
            """
            {"access_token": "access", "csrf_token": "csrf", "expires_in": 900, "token_type": "Bearer",
             "user": {"id": "user", "name": "Made-up Person", "email": "\(email)"}}
            """,
            headers: ["Set-Cookie: refresh_token=refresh; Path=/api/v1/auth; HttpOnly"]
        )
    }

    private enum Request {
        case list, invitation
    }

    /// What the server knows.
    private final class World: Sendable {
        /// The names of the inventories of the person.
        let inventories = Mutex<[String]>([])
        let household = StubHousehold()
        /// The requests that fail once: the first look at the invitation, and the list after a new inventory.
        let failures = Mutex<Set<Request>>([.invitation])

        func fails(_ request: Request) -> Bool { failures.withLock { $0.remove(request) != nil } }
    }
}
