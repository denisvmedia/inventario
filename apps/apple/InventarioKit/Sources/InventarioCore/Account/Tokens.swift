import Foundation

/// A token that lets another program work with the inventories of the person. The server shows its secret only once.
public struct AccessToken: Sendable, Equatable, Identifiable, Confidential {
    public let id: String
    public let name: String
    /// Nil for a scope that this version does not know.
    public let scope: TokenScope?
    /// The only inventory that the token is good for, if there is one.
    public let inventory: Inventory.ID?
    public let expires: Date?
    public let hasExpired: Bool
    public let lastUse: Date?

    public init(
        id: String, name: String, scope: TokenScope?, inventory: Inventory.ID?, expires: Date?, hasExpired: Bool,
        lastUse: Date?
    ) {
        self.id = id
        self.name = name
        self.scope = scope
        self.inventory = inventory
        self.expires = expires
        self.hasExpired = hasExpired
        self.lastUse = lastUse
    }
}

extension AccessToken: WireModel {
    enum Field: String {
        case id, name, scope, expired
        case inventory = "group_id"
        case expires = "expires_at"
        case lastUse = "last_used_at"
    }

    enum ListField: String {
        case tokens
    }

    static let schemas = [
        WireSchema("apiserver.APITokenView", [Field.id, .name, .scope, .expired, .inventory, .expires, .lastUse]),
        WireSchema("apiserver.APITokensListResponse", [ListField.tokens]),
        WireSchema("apiserver.CreateAPITokenResponse", names: [secret])
    ]

    fileprivate static let secret = "secret"

    init(_ row: JSONValue) throws(Failure) {
        let inventory = row[Field.inventory].text
        self.init(
            id: try row.needed(Field.id), name: row[Field.name].text,
            scope: TokenScope(rawValue: row[Field.scope].text), inventory: inventory.isBlank ? nil : inventory,
            expires: row[Field.expires].moment, hasExpired: row[Field.expired].flag ?? false,
            lastUse: row[Field.lastUse].moment
        )
    }
}

/// What another program needs to use a token. The person copies it from the screen.
public struct TokenSecret: Sendable, Equatable, Confidential {
    public let text: String

    public init(text: String) {
        self.text = text
    }
}

/// What a person enters for a new token.
public struct NewAccessToken: Sendable, Equatable, Confidential {
    public static let longestName = 100
    /// How many days a token is good for, unless the person chooses another day.
    public static let usualDays = 90

    let name: String
    let scope: TokenScope
    let inventory: Inventory.ID?
    /// The token is good until the end of this day.
    let lastDay: Date?
    let password: Secret?
    let code: Secret?

    /// `inventory` counts only for `TokenScope.intake`, which needs one. `password` is nil for an account without one,
    /// and `code` for one without a second step.
    public init(
        name: String, scope: TokenScope, inventory: Inventory.ID?, lastDay: Date?, password: Secret?, code: Secret?
    ) {
        self.name = name
        self.scope = scope
        self.inventory = inventory
        self.lastDay = lastDay
        self.password = password
        self.code = code
    }

    /// `calendar` knows the time zone in which the last day ends.
    func body(calendar: Calendar) -> JSONValue {
        var body: JSONObject = ["name": .text(name.trimmed), "scope": .text(scope.rawValue)]
        if scope == .intake { body["group_id"] = inventory.map(JSONValue.text) }
        let end = lastDay.flatMap { calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: $0)) }
        body["expires_at"] = end.map { .text($0.formatted(.iso8601)) }
        body["current_password"] = password.map { .text($0.value) }
        if let code { body[code.verificationField] = .text(code.value) }
        return .object(body)
    }
}

extension Connection {
    public func accessTokens() async throws -> [AccessToken] {
        try await api(AccessTokens.list)[AccessToken.ListField.tokens].list.map { try AccessToken($0) }
    }

    /// Creates a token and returns its secret, which nobody can read again.
    public func create(_ token: NewAccessToken, calendar: Calendar = .current) async throws -> TokenSecret {
        let answer = try await api(AccessTokens.create, body: token.body(calendar: calendar))
        return TokenSecret(text: try answer.needed(AccessToken.secret))
    }

    /// Programs with this token lose their access at once.
    public func deleteAccessToken(_ id: AccessToken.ID) async throws {
        do {
            _ = try await api(AccessTokens.delete, id)
        } catch Failure.missing {
            // Somebody has deleted it already.
        }
    }
}
