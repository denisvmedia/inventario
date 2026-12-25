import Foundation
import InventarioCore

/// What the page of the access tokens asks the server for.
protocol TokenService: Sendable {
    func accessTokens() async throws -> [AccessToken]
    func create(_ token: NewAccessToken, calendar: Calendar) async throws -> TokenSecret
    func deleteAccessToken(_ id: AccessToken.ID) async throws
    func profile() async throws -> AccountProfile
    func twoStepStatus() async throws -> TwoStepStatus
}

extension Connection: TokenService {}

/// What the person has to prove before the server creates a token.
struct TokenNeeds: Equatable, Sendable {
    let password: Bool
    let code: Bool

    init(password: Bool, code: Bool) {
        self.password = password
        self.code = code
    }

    init(of service: any TokenService) async throws {
        async let profile = service.profile()
        async let status = service.twoStepStatus()
        self.init(password: try await profile.hasPassword, code: try await status != .off)
    }
}

/// What is in the form for a new access token.
struct TokenForm: Equatable, Confidential {
    enum Field: Hashable {
        case name, password, code
    }

    enum Answer: Equatable {
        case created(TokenSecret)
        /// The account has got a password or a second step on another device, and the form has no field for it.
        case needsMore(TokenNeeds)
    }

    var name = "" {
        didSet { name = name.cut(to: NewAccessToken.longestName) }
    }
    var scope = TokenScope.readOnly
    /// Counts for a token that only delivers documents. The server binds such a token to one inventory.
    var inventory: Inventory.ID?
    var hasEnd = true
    var lastDay: Date
    var password = ""
    var code = "" {
        didSet { code = SignInModel.digits(of: code) }
    }
    var needs: TokenNeeds

    init(_ needs: TokenNeeds, today: Date = .now, calendar: Calendar = .current) {
        self.needs = needs
        lastDay = calendar.date(byAdding: .day, value: NewAccessToken.usualDays, to: today) ?? today
    }

    var isEdited: Bool { !name.isBlank || !password.isEmpty || !code.isEmpty }

    /// Nil while the form cannot be sent.
    var token: NewAccessToken? {
        guard !name.isBlank, scope != .intake || inventory != nil, !needs.password || !password.isEmpty,
            !needs.code || code.count == SignInModel.codeLength
        else { return nil }
        return NewAccessToken(
            name: name, scope: scope, inventory: inventory, lastDay: hasEnd ? lastDay : nil,
            password: needs.password ? Secret(password) : nil, code: needs.code ? Secret(code) : nil
        )
    }

    /// The field that a refusal is about. Nil if it is about none, or if the form does not have the field.
    func field(of failure: Failure?) -> Field? {
        switch failure {
        case .wrongPassword where needs.password: .password
        case .wrongCode where needs.code: .code
        default: nil
        }
    }

    /// Creates the token.
    func send(_ token: NewAccessToken, to service: any TokenService) async throws -> Answer {
        do {
            return .created(try await service.create(token, calendar: .current))
        } catch let failure as Failure {
            guard [.wrongPassword, .wrongCode].contains(failure), field(of: failure) == nil,
                let new = try? await TokenNeeds(of: service), new != needs
            else { throw failure }
            return .needsMore(new)
        }
    }
}

extension TokenScope {
    var title: LocalizedStringResource {
        switch self {
        case .readOnly: .Account.tokenRead
        case .readWrite: .Account.tokenWrite
        case .intake: .Account.tokenIntake
        }
    }
}
