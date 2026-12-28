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
    /// Signs in a person who may only look at their inventory, "Library".
    static let passwordOfViewer = "Password6"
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

    /// `delay` is the time that each answer takes. `offersProvider` adds a provider whose person has a second step. A
    /// server that has stopped can start again with its `world` and on its `port`.
    static func start(
        delay: Duration = .zero, offersProvider: Bool = false, redirects: Bool = false,
        in world: World = World(), port: Int = 0,
        respond: @escaping @Sendable (StubServer.Request) -> Reply? = { _ in nil }
    ) async throws -> StubServer {
        isRefusing.withLock { $0 = false }
        let account = StubAccount()
        return try await StubServer(port: port) { request in
            try? await Task.sleep(for: delay)
            if let reply = respond(request) { return reply }
            if offersProvider, let answer = providerAnswer(request, account, redirects) { return answer }
            return await answer(request, in: world, account)
        }
    }

    private static func providerAnswer(
        _ request: StubServer.Request, _ account: StubAccount, _ redirects: Bool
    ) -> Reply? {
        let path = "/api/v1/auth/oauth/mobile"
        switch request.target.split(separator: "?").first.map(String.init) {
        case "\(path)/providers":
            return .json(#"{"can_link": true, "providers": [{"name": "oidc", "display_name": "Sample ID"}]}"#)
        case "\(path)/oidc/start":
            // The provider and the return page of the server in one.
            let query = URLComponents(string: request.target)?.queryItems ?? []
            let state = query.first { $0.name == "state" }?.value ?? ""
            if redirects, query.contains(URLQueryItem(name: "return", value: "redirect")) {
                let location = "uk.vojt.denis.inventario:/oauth2redirect?state=\(state)&grant=stub-grant"
                return .whole(302, Data(), headers: ["Location: \(location)", "Cache-Control: no-store"])
            }
            let back = "uk.vojt.denis.inventario:/oauth2redirect?state=\(state)&amp;grant=stub-grant"
            let page = "<!doctype html><title>Sample ID</title><h1><a href=\"\(back)\">Open Inventario</a></h1>"
            return .whole(200, Data(page.utf8), headers: ["Content-Type: text/html; charset=utf-8"])
        case "\(path)/link":
            guard request.text.contains(#""grant":"stub-grant""#) else { return .status(400) }
            account.linked.withLock { $0 = true }
            return .status(204)
        case "/api/v1/auth/oauth/identities":
            let row = #"{"provider":"oidc","email":"linked@example.org"}"#
            return .json(#"{"identities":[\#(account.linked.withLock { $0 } ? row : "")]}"#)
        case "/api/v1/auth/oauth/oidc" where request.method == "DELETE":
            account.linked.withLock { $0 = false }
            return .status(204)
        case "\(path)/exchange":
            return request.text.contains(#""grant":"stub-grant""#) ? secondStep : .status(401)
        default: return nil
        }
    }

    /// Starts a server whose inventory "Home" and item "Bicycle" have the slug and the id that they have on another
    /// server. It takes each upload and never answers.
    static func startTwin(slug: String, bicycle: String) async throws -> StubServer {
        let (world, account) = (World(), StubAccount())
        return try await StubServer { request in
            guard !request.target.hasSuffix("/uploads/file") else { return .silence }
            let target = request.target.replacing("/g/\(slug)", with: "/g/home").replacing(bicycle, with: "2")
            let answer = await answer(
                StubServer.Request(
                    method: request.method, target: target, headers: request.headers, body: request.body,
                    connection: request.connection
                ), in: world, account
            )
            return answer.replacing([
                "\"slug\": \"home\"": "\"slug\": \"\(slug)\"", "\"id\":\"2\"": "\"id\":\"\(bicycle)\"",
                "\"2\": {\"file_id\"": "\"\(bicycle)\": {\"file_id\""
            ])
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
        case passwordOfViewer: session(of: world, with: ["Library"])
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
        case (let method, let path):
            return world.files.answer(request, path) ?? world.inbox.answer(request, path)
                ?? world.formAnswer(request, path)
                ?? world.places.answer(request, path) ?? careAnswer(method, path, request.target, body, in: world)
                ?? world.bulk.answer(request, path) ?? itemAnswer(method, path, request.target)
        }
    }

    /// The records of the items of "Home" and "Library". Nil for a request about something else.
    private static func careAnswer(
        _ method: String, _ path: String, _ target: String, _ body: [String: Any], in world: World
    ) -> Reply? {
        let parts = path.split(separator: "/").dropFirst(3)
        guard ["home", "library"].contains(parts.first) else { return nil }
        let query = URLComponents(string: target)?.queryItems ?? []
        return world.care.answer(method, parts.dropFirst().joined(separator: "/"), query, body)
    }

    private static func itemAnswer(_ method: String, _ path: String, _ target: String) -> Reply {
        switch method {
        case "GET" where path.hasPrefix("/api/v1/files/download/"):
            return StubContents.answer(path) ?? .status(404)
        case "GET" where path.hasPrefix("/api/v1/g/"): return list(of: path, target)
        // A write about an item or a file is taken and changes nothing.
        case _ where path.hasPrefix("/api/v1/g/home/commodities/"): return .json("{}")
        case _ where path.hasPrefix("/api/v1/g/home/files/"): return .json("{}")
        default: return .status(404)
        }
    }

    /// "Home" and "Library" have items. Each list of another inventory is empty.
    private static func list(of path: String, _ target: String) -> Reply {
        let parts = path.split(separator: "/").dropFirst(3)
        let query = URLComponents(string: target)?.queryItems ?? []
        let hasItems = ["home", "library"].contains(parts.first)
        let path = parts.dropFirst().joined(separator: "/")
        let answer = hasItems ? StubItemPage.answer(path, query) ?? StubItems.answer(path, query) : nil
        return .json(answer ?? #"{"data": [], "meta": {}}"#)
    }

    private static let secondStep = Reply.json(#"{"mfa_required": true, "mfa_token": "token"}"#)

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
        // Each other list about an inventory is empty. Its items have answers of their own.
        case ("GET", _) where path[2] == "groups": return .json(#"{"data": [], "meta": {}}"#)
        default: return nil
        }
    }

    /// The id of an inventory is its name.
    private static func group(_ name: String, in world: World) -> String {
        let hidden = world.household.hiddenSections.map { "\"\($0)\"" }.joined(separator: ",")
        return """
            {"id": "\(name)", "type": "groups", "attributes": {
              "name": "\(name)", "slug": "\(name.lowercased())", "group_currency": "EUR",
              "current_user_role": "\(name == "Library" ? "viewer" : "owner")", "hidden_sections": [\(hidden)]}}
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
    /// The session lasts a day, because a test on a real device can take longer than the 15 minutes of a real server.
    private static func session(of world: World, with inventories: [String]) -> Reply {
        world.inventories.withLock { $0 = inventories }
        return .json(
            """
            {"access_token": "access", "csrf_token": "csrf", "expires_in": 86400, "token_type": "Bearer",
             "user": {"id": "user", "name": "Made-up Person", "email": "\(email)"}}
            """,
            headers: ["Set-Cookie: refresh_token=refresh; Path=/api/v1/auth; HttpOnly"]
        )
    }

    fileprivate enum Request {
        case list, invitation
    }

    /// What the server knows.
    final class World: Sendable {
        /// What the items are lent out for, when they need maintenance, and so on.
        fileprivate let care = StubCare()
        /// The names of the inventories of the person.
        fileprivate let inventories = Mutex<[String]>([])
        fileprivate let household = StubHousehold()
        /// The requests that fail once: the first look at the invitation, and the list after a new inventory.
        fileprivate let failures = Mutex<Set<Request>>([.invitation])
        let files: StubFiles
        let places = StubPlaces()
        let bulk = StubBulk()
        /// The drafts, and the items that tests add.
        let forms: StubForms
        /// It has the drafts, and nothing else before a test adds something.
        let inbox: StubInbox

        init(_ files: StubFiles = StubFiles()) {
            self.files = files
            forms = StubForms { files.move(from: $0, to: $1) }
            inbox = StubInbox(forms: forms)
        }

        /// Nil for a request about something else, such as one of the items that are there from the start.
        fileprivate func formAnswer(_ request: StubServer.Request, _ path: String) -> Reply? {
            let isForm = path.contains("/drafts") || path.contains("/commodities/item-")
                || path.hasSuffix("/commodities/scan")
                || request.method == "POST" && path.hasSuffix("/sellers")
            return isForm ? forms.answer(request) : nil
        }

        fileprivate func fails(_ request: Request) -> Bool { failures.withLock { $0.remove(request) != nil } }
    }
}
