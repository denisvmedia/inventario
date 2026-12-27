/// The rule for a new password that an app can check. Which passwords are too easy only the server knows.
public enum NewPassword {
    static let shortest = 8
    static let longest = 256

    /// What is wrong with it before it is sent. The server counts code points, so an accent can count as a character.
    public static func problem(_ password: String) -> Failure? {
        switch password.unicodeScalars.count {
        case 0, shortest...longest: nil
        case ..<shortest: .passwordShort
        default: .passwordLong
        }
    }
}

extension Failure {
    /// Whether it is about the password that a person has chosen, and not about the rest of the form.
    public var isAboutNewPassword: Bool {
        switch self {
        case .passwordShort, .passwordLong, .passwordCommon, .passwordPersonal, .passwordPattern: true
        default: false
        }
    }
}
