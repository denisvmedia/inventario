import InventarioCore

/// What is in the form for a new account.
struct NewAccountForm: Equatable, Confidential {
    enum Field: Hashable {
        case name, email, password, invitation
    }

    static let longestName = 100
    static let longestEmail = 254

    let endpoint: Endpoint
    var name = "" {
        didSet { name = name.cut(to: Self.longestName) }
    }
    var email: String {
        didSet { email = email.cut(to: Self.longestEmail) }
    }
    /// It is never cut: the person would not notice, and could not sign in with it later.
    var password = ""
    /// The link of an invitation of this server, or its token.
    var invitation = ""

    /// The email from the page before.
    private let givenEmail: String

    init(endpoint: Endpoint, email: String = "") {
        self.endpoint = endpoint
        self.email = email
        givenEmail = email
    }

    var passwordProblem: Failure? { NewPassword.problem(password) }

    /// The field that an answer of the server is about, or nil if it is about none.
    static func field(of failure: Failure?) -> Field? {
        if failure?.isAboutNewPassword == true { return .password }
        return failure == .registrationClosed ? .invitation : nil
    }

    /// The fields with a text that is wrong. An empty field is not wrong, only missing.
    var problems: Set<Field> {
        var problems: Set<Field> = []
        if !email.isBlank, !email.isEmailAddress { problems.insert(.email) }
        if passwordProblem != nil { problems.insert(.password) }
        // An account without its invitation is of no use to the person, so the form does not leave out a wrong one.
        if !invitation.isBlank, endpoint.invitation(invitation) == nil { problems.insert(.invitation) }
        return problems
    }

    /// The problems that are worth a text while the person is in a field. A password that is still too short is none:
    /// they may be reading it from somewhere, and the hint says how long it has to be.
    func problems(in field: Field?) -> Set<Field> {
        field == .password && passwordProblem == .passwordShort ? problems.subtracting([.password]) : problems
    }

    /// Whether there is something in it that would be lost.
    var isEdited: Bool { !name.isBlank || email != givenEmail || !password.isEmpty || !invitation.isBlank }

    /// Nil while the form cannot be sent.
    var account: NewAccount? {
        guard !name.isBlank, !email.isBlank, !password.isEmpty, problems.isEmpty else { return nil }
        return NewAccount(
            name: name, email: email, password: Secret(password), invitation: endpoint.invitation(invitation)
        )
    }
}
