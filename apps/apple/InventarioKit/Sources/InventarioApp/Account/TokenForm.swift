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

/// What is in the form for a new access token.
struct TokenForm: Equatable, Confidential {
    enum Field: Hashable {
        case name, password, code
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
    /// Whether the server asks for the password and for the code before it creates a token.
    let needsPassword: Bool
    let needsCode: Bool

    init(needsPassword: Bool, needsCode: Bool, today: Date = .now, calendar: Calendar = .current) {
        self.needsPassword = needsPassword
        self.needsCode = needsCode
        lastDay = calendar.date(byAdding: .day, value: NewAccessToken.usualDays, to: today) ?? today
    }

    var isEdited: Bool { !name.isBlank || !password.isEmpty || !code.isEmpty }

    /// Nil while the form cannot be sent.
    var token: NewAccessToken? {
        guard !name.isBlank, scope != .intake || inventory != nil, !needsPassword || !password.isEmpty,
            !needsCode || code.count == SignInModel.codeLength
        else { return nil }
        return NewAccessToken(
            name: name, scope: scope, inventory: inventory, lastDay: hasEnd ? lastDay : nil,
            password: needsPassword ? Secret(password) : nil, code: needsCode ? Secret(code) : nil
        )
    }

    /// The field that an answer of the server is about, or nil if it is about none.
    static func field(of failure: Failure?) -> Field? {
        switch failure {
        case .wrongPassword: .password
        case .wrongCode: .code
        default: nil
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
