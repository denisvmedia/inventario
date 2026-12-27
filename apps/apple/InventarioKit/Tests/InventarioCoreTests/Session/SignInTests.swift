import Foundation
import Testing

@testable import InventarioCore

@Suite(.timeLimit(.minutes(5)))
struct SignInTests {
    @Test
    func signingInKeepsTheSession() async throws {
        let server = try await StubServer { $0.target.hasSuffix("login") ? .signedIn("A") : .json("{}") }
        let connection = try Connection.sample(server, session: nil)

        let result = try await connection.login(email: "person@example.org", password: Secret("pass\"word"))
        _ = try await connection.api(Things.create)

        #expect(result == .signedIn(.sample))
        #expect(server.targets == ["POST /api/v1/auth/login", "POST /api/v1/things"])
        #expect(try server.sent(0).text == #"{"email":"person@example.org","password":"pass\"word"}"#)
        #expect(try server.sent(0)["Cookie"] == nil)
        #expect(try server.sent(1)["Authorization"] == "Bearer access-A")
        #expect(try server.sent(1)["Cookie"] == "refresh_token=refresh-A")
        #expect(try server.sent(1)["X-CSRF-Token"] == "csrf-A")
    }

    @Test
    func theSecondStepSendsTheCode() async throws {
        let server = try await StubServer { request in
            request.target.hasSuffix("mfa") ? .signedIn("A") : .json(#"{"mfa_required": true, "mfa_token": "step"}"#)
        }
        let connection = try Connection.sample(server, session: nil)

        let first = try await connection.login(email: "person@example.org", password: Secret("password"))
        #expect(first == .needsCode(Secret("step")))
        await #expect(throws: Failure.expired) { try await connection.api(Things.list) }
        let second = try await connection.verify(Secret("step"), code: Secret(" 123456 "), isBackup: false)
        #expect(second == .signedIn(.sample))
        _ = try await connection.verify(Secret("step"), code: Secret("abcd"), isBackup: true)

        #expect(server.targets[1] == "POST /api/v1/auth/login/mfa")
        #expect(try server.sent(1).text == #"{"mfa_token":"step","totp_code":"123456"}"#)
        #expect(try server.sent(2).text == #"{"mfa_token":"step","backup_code":"abcd"}"#)
    }

    @Test
    func aWrongCodeIsNotTakenForAWrongPassword() async throws {
        let server = try await StubServer { _ in .status(401, "Invalid credentials") }
        let connection = try Connection.sample(server, session: nil)

        await #expect(throws: Failure.credentials) {
            try await connection.login(email: "person@example.org", password: Secret("password"))
        }
        await #expect(throws: Failure.wrongCode) {
            try await connection.verify(Secret("step"), code: Secret("123456"), isBackup: false)
        }
    }

    @Test
    func theOperatorsHaveASignInOfTheirOwn() async throws {
        let server = try await StubServer { request in
            guard request.target.contains("auth") else { return .json("{}") }
            return .json(
                """
                {"access_token": "access", "expires_in": 900, "token_type": "Bearer",
                 "user": {"id": "op", "name": "Operator", "email": "op@example.org", "role": "support"}}
                """,
                headers: ["Set-Cookie: backoffice_refresh_token=refresh; Path=/api/v1/backoffice/auth"]
            )
        }
        let connection = try Connection.sample(server, on: .operator, session: nil)

        let result = try await connection.login(email: "op@example.org", password: Secret("password"))
        _ = try await connection.verify(Secret("step"), code: Secret("123456"), isBackup: false)
        _ = try await connection.api(Things.list)

        #expect(result == .signedIn(Account(id: "op", name: "Operator", email: "op@example.org", role: "support")))
        #expect(server.targets[0] == "POST /api/v1/backoffice/auth/login")
        #expect(server.targets[1] == "POST /api/v1/backoffice/auth/login/mfa")
        #expect(try server.sent(2)["Cookie"] == "backoffice_refresh_token=refresh")
    }

    @Test(arguments: [
        // The server deletes the cookies of older versions in the same answer.
        (["refresh_token=; Path=/api/v1/auth; Max-Age=0", "refresh_token=new; Path=/api/v1"], "new"),
        (["refresh_token=new; Path=/api/v1", "refresh_token=; Path=/api/v1/auth; Max-Age=0"], "new"),
        (["refresh_token=first", "refresh_token=last"], "last"),
        (["refresh_token=new", "refresh_token=old; Expires=Wed, 01 Jan 2020 00:00:00 GMT"], "new"),
        (["refresh_token=new", "refresh_token=; Path=/other", "other=x"], "new"),
        (["refresh_token=new; Domain=127.0.0.1", "refresh_token=foreign; Domain=example.org"], "new"),
        (["refresh_token=new; Expires=Fri, 01 Jan 2100 00:00:00 GMT; Secure; SameSite=Strict"], "new")
    ])
    func theLastLivingCookieOfThisServerIsTheRefreshToken(cookies: [String], expected: String) async throws {
        let server = try await StubServer { _ in .signedIn("A", cookies: cookies) }
        let connection = try Connection.sample(server, session: nil)
        _ = try await connection.login(email: "person@example.org", password: Secret("password"))
        _ = try? await connection.api(Things.list)

        #expect(try server.sent(1)["Cookie"] == "refresh_token=\(expected)")
    }

    @Test(arguments: [
        [], ["refresh_token="], ["refresh_token=x; Max-Age=0"], ["other=x"], ["backoffice_refresh_token=x"],
        ["refresh_token=x; Domain=example.org"]
    ])
    func aSignInWithoutARefreshTokenIsUnexpected(cookies: [String]) async throws {
        let server = try await StubServer { _ in .signedIn("A", cookies: cookies) }
        let connection = try Connection.sample(server, session: nil)

        await #expect(throws: Failure.unexpected) {
            try await connection.login(email: "person@example.org", password: Secret("password"))
        }
        await #expect(throws: Failure.expired) { try await connection.api(Things.list) }
    }

    @Test(arguments: [
        "{}", #"{"access_token": "a", "csrf_token": "c", "expires_in": 9}"#,
        #"{"access_token": "", "csrf_token": "c", "expires_in": 9, "user": {"id": "1"}}"#,
        #"{"access_token": "a", "csrf_token": "c", "user": {"id": "1"}}"#
    ])
    func aSignInAnswerWithAPartMissingIsUnexpected(body: String) async throws {
        let server = try await StubServer { _ in .json(body, headers: ["Set-Cookie: refresh_token=x"]) }

        await #expect(throws: Failure.unexpected) {
            try await Connection.sample(server, session: nil).login(email: "a", password: Secret("b"))
        }
    }

    /// The server signs a person in even when it cannot store the token against forged requests.
    @Test
    func aSignInWithoutATokenAgainstForgedRequestsIsGood() async throws {
        let server = try await StubServer { _ in
            .json(
                #"{"access_token": "a", "csrf_token": "", "expires_in": 9223372036854775807, "user": {"id": "1"}}"#,
                headers: ["Set-Cookie: refresh_token=x"]
            )
        }
        let connection = try Connection.sample(server, session: nil)
        _ = try await connection.login(email: "a", password: Secret("b"))
        _ = try await connection.api(Things.create)

        #expect(try server.sent(1)["Authorization"] == "Bearer a")
        #expect(try server.sent(1)["X-CSRF-Token"] == nil)
    }

    /// The person can leave the app as soon as the page of a provider is closed.
    @Test(arguments: [false, true])
    func theAppCanWaitForASignIn(hasGrant: Bool) async throws {
        let held = Latch()
        let server = try await StubServer { _ in
            await held.wait()
            return .signedIn("A")
        }
        let store = TestStore()
        let connections = try await Connections.sample(server, session: nil, store: store)
        let connection = try await connections.connection
        let signIn = Task {
            guard hasGrant else {
                return try await connection.login(email: "person@example.org", password: Secret("password"))
            }
            return try await connection.signIn(with: ProviderGrant(Secret("grant"), verifier: Secret("verifier")))
        }
        try await server.request(0)
        let waiting = Task.immediate {
            await connections.settled()
            return store.read()?.session
        }
        // The actor has taken up the wait when it answers this.
        #expect(await connections.active?.account == nil)
        held.open()

        #expect(await waiting.value?.access == Secret("access-A"))
        #expect(try await signIn.limitedValue == .signedIn(.sample))
    }

    @Test
    func aRequestBeforeSigningInCarriesNoSession() async throws {
        let server = try await StubServer()
        _ = try await Connection.sample(server).ask(Things.create, body: ["email": "person@example.org"])

        for header in ["Authorization", "Cookie", "X-CSRF-Token"] { #expect(try server.sent(0)[header] == nil) }
    }
}
