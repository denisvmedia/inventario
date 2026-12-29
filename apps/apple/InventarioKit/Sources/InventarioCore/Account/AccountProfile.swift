/// What the server knows about the account that is signed in.
public struct AccountProfile: Sendable, Equatable, Confidential {
    public let account: Account
    /// Whether the account has a password. One that signs in through a provider can be without.
    public let hasPassword: Bool
    public let hasPhoto: Bool
    /// The inventory that the person has chosen to start with, if there is one.
    public let defaultInventory: Inventory.ID?

    public static let longestName = 100

    public init(account: Account, hasPassword: Bool, hasPhoto: Bool, defaultInventory: Inventory.ID?) {
        self.account = account
        self.hasPassword = hasPassword
        self.hasPhoto = hasPhoto
        self.defaultInventory = defaultInventory
    }
}

extension AccountProfile: WireModel {
    enum Field: String {
        case hasPassword = "has_password"
        case photo = "avatar_path"
        case defaultInventory = "default_group_id"
    }

    static let schemas = [WireSchema("models.User", [Field.hasPassword, .photo, .defaultInventory])]

    init(_ data: JSONValue) throws(Failure) {
        account = try Account(data)
        // Without the field the app asks for a password. The server then says whether it is right.
        hasPassword = data[Field.hasPassword].flag ?? true
        hasPhoto = !data[Field.photo].text.isBlank
        let inventory = data[Field.defaultInventory].text
        defaultInventory = inventory.isBlank ? nil : inventory
    }
}

/// What a person has changed in their profile. What is nil stays as it is.
public struct ProfileChange: Sendable, Equatable {
    public var name: String?
    /// The server refuses to forget the inventory of a person who has one, so there is no value for that.
    public var defaultInventory: Inventory.ID?

    public init(name: String? = nil, defaultInventory: Inventory.ID? = nil) {
        self.name = name
        self.defaultInventory = defaultInventory
    }

    var body: JSONValue {
        var body = JSONObject()
        body[Account.Field.name.rawValue] = name.map { .text($0.trimmed) }
        body[AccountProfile.Field.defaultInventory.rawValue] = defaultInventory.map(JSONValue.text)
        return .object(body)
    }
}

extension Connection {
    /// Only this answer says whether the account has a password.
    public func profile() async throws -> AccountProfile {
        try AccountProfile(try await api(Profile.read))
    }

    /// Saves the change. The session has the new name from now on.
    public func save(_ change: ProfileChange) async throws {
        let start = try current()
        let answer = try await api(Profile.update, body: change.body)
        await rename(try Account(answer), since: start)
    }

    /// Deletes the account and ends all its sessions. `password` is nil for an account that has none.
    public func deleteAccount(password: Secret?) async throws {
        var body = JSONObject()
        body["password"] = password.map { .text($0.value) }
        _ = try await api(Profile.delete, body: .object(body))
    }
}

// MARK: - Changes that end every session

extension Connection {
    /// Changes the password and signs in again with the new one, because the server ends every session of the account.
    /// `old` is nil for an account without a password. When the account has a second step, or the sign-in fails, the
    /// session is over, and the person sees the sign-in.
    public func changePassword(from old: Secret?, to new: Secret) async throws {
        var body: JSONObject = ["new_password": .text(new.value)]
        body["current_password"] = old.map { .text($0.value) }
        try await signInAgain(with: new, after: Profile.changePassword, body: .object(body), unfit: .wrongPassword)
    }

    /// Turns the second step off and signs in again, because the server ends every session of the account.
    public func turnOffTwoStep(password: Secret, code: Secret) async throws {
        try await signInAgain(
            with: password, after: SecondStep.turnOff,
            body: ["password": .text(password.value), code.verificationField: .text(code.value)], unfit: .invalidFields
        )
    }
}
