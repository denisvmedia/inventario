/// The account of the person who is signed in.
enum Profile {
    static let read = APIOperation(.get, "/auth/me")
    static let update = APIOperation(.put, "/auth/me")
    static let delete = APIOperation(.delete, "/auth/me")
    static let changePassword = APIOperation(.post, "/auth/change-password")
}

enum ProfilePhoto {
    static let read = APIOperation(.get, "/auth/me/avatar")
    static let write = APIOperation(.post, "/auth/me/avatar")
    static let delete = APIOperation(.delete, "/auth/me/avatar")
}

/// The code that the server asks for after the password.
enum SecondStep {
    static let status = APIOperation(.get, "/auth/mfa/status")
    static let setUp = APIOperation(.post, "/auth/mfa/setup")
    static let turnOn = APIOperation(.post, "/auth/mfa/verify")
    static let newBackupCodes = APIOperation(.post, "/auth/mfa/regenerate-backup-codes")
    static let turnOff = APIOperation(.post, "/auth/mfa/disable")
}

/// The sessions of the account, and the sign-ins of the past.
enum Devices {
    static let list = APIOperation(.get, "/users/me/sessions")
    static let signOut = APIOperation(.delete, "/users/me/sessions/{id}")
    static let signOutOthers = APIOperation(.delete, "/users/me/sessions")
    static let history = APIOperation(.get, "/users/me/login-history")
}

enum AccessTokens {
    static let list = APIOperation(.get, "/users/me/api-tokens")
    static let create = APIOperation(.post, "/users/me/api-tokens")
    static let delete = APIOperation(.delete, "/users/me/api-tokens/{id}")
}

/// The archives with everything that the server knows about the person.
enum PersonalCopies {
    static let list = APIOperation(.get, "/users/me/data-exports")
    static let request = APIOperation(.post, "/users/me/data-exports")
    static let link = APIOperation(.post, "/users/me/data-exports/{id}/download-url")
    static let content = APIOperation(.get, "/data-exports/{id}")
}

enum FeedbackBox {
    static let send = APIOperation(.post, "/feedback")
}
