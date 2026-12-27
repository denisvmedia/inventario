import Foundation

/// What the server gave out at the last sign-in or renewal.
public struct Session: Sendable, Equatable {
    public let account: Account
    let access: Secret
    /// Nil in a session that the server does not renew, such as the one of an operator who acts as a user.
    let refresh: Secret?
    /// Nil on the plane of the operators, which has none, and when the server could not store one. The next renewal
    /// brings another.
    let csrf: Secret?
    let expiresAt: Date

    /// The same session with other facts about its person.
    func with(_ account: Account) -> Session {
        Session(account: account, access: access, refresh: refresh, csrf: csrf, expiresAt: expiresAt)
    }
}

/// The answer to a password or a code.
public enum SignInResult: Sendable, Equatable {
    case signedIn(Account)
    /// The account has a second step. The secret goes to `Connection.verify` together with the code.
    case needsCode(Secret)
    /// The app has not let the account in, for a reason that the person knows. Nobody is signed in.
    case declined
}

extension Session: WireModel {
    enum Field: String {
        case user
        case access = "access_token"
        case csrf = "csrf_token"
        case lifetime = "expires_in"
    }

    enum StepField: String {
        case isNeeded = "mfa_required"
        case token = "mfa_token"
    }

    static let schemas = [
        WireSchema("apiserver.LoginResponse", [Field.user, .access, .csrf, .lifetime]),
        WireSchema("apiserver.BackofficeLoginResponse", [Field.user, .access, .lifetime]),
        WireSchema("apiserver.BackofficeMFARequiredResponse", [StepField.isNeeded, .token])
    ]

    /// A year, in seconds. No server means more, and a date far beyond it would not fit into the stored form.
    private static let longestLifetime = 365 * 24 * 3600

    /// Reads the answer that arrived at `now`. The refresh token is only in a cookie, and a session without one would
    /// end by itself, so such an answer is a mistake.
    init(
        _ data: JSONValue, _ response: HTTPURLResponse, on plane: Plane, of endpoint: Endpoint, now: Date
    ) throws(Failure) {
        guard let refresh = Self.refreshToken(in: response, on: plane, of: endpoint, now: now),
            let lifetime = data[Field.lifetime].int
        else { throw .unexpected }
        account = try Account(data[Field.user])
        access = Secret(try data.needed(Field.access))
        let csrf = data[Field.csrf].text
        self.csrf = plane == .operator || csrf.isBlank ? nil : Secret(csrf)
        self.refresh = refresh
        expiresAt = now.addingTimeInterval(TimeInterval(min(max(lifetime, 0), Self.longestLifetime)))
    }

    /// The last cookie of the plane counts: next to the new one the server deletes those that older versions have
    /// set.
    private static func refreshToken(
        in response: HTTPURLResponse, on plane: Plane, of endpoint: Endpoint, now: Date
    ) -> Secret? {
        guard let url = response.url, let headers = response.allHeaderFields as? [String: String] else { return nil }
        return HTTPCookie.cookies(withResponseHeaderFields: headers, for: url).last { cookie in
            cookie.name == plane.cookie && !cookie.value.isBlank && cookie.expiresDate.map { $0 > now } ?? true
                && endpoint.isHost(cookie.domain)
        }.map { Secret($0.value) }
    }
}
