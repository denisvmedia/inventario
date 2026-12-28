import Foundation

extension Secret {
    /// An authenticator code has six digits. Any other input goes to the backup-code field intact.
    public init?(verificationCode: String) {
        let compact = verificationCode.filter { $0.isLetter || $0.isNumber }
        guard compact.count >= 6 else { return nil }
        self.init(Self.isAuthenticatorCode(compact) ? compact : verificationCode.trimmed)
    }

    private static func isAuthenticatorCode(_ code: String) -> Bool {
        code.count == 6 && code.allSatisfy { $0.isASCII && $0.isNumber }
    }

    var verificationField: String { Self.isAuthenticatorCode(value) ? "totp_code" : "backup_code" }
}

/// Whether the account has a second step.
public enum TwoStepStatus: Sendable, Equatable {
    case off
    case active(backupCodes: Int)
}

extension TwoStepStatus: WireModel {
    enum Field: String {
        case state
        case backupCodes = "backup_codes_remaining"
    }

    static let schemas = [WireSchema("apiserver.MFAStatusResponse", [Field.state, .backupCodes])]

    /// A setup that was begun and not finished counts as off.
    init(_ data: JSONValue) {
        self = data[Field.state].text == "active" ? .active(backupCodes: data[Field.backupCodes].int ?? 0) : .off
    }
}

/// What an authenticator app needs to make the codes of the account.
public struct TwoStepSetup: Sendable, Equatable, Confidential {
    /// An address that opens an authenticator app. It has the key in it.
    public let address: URL
    /// The key for typing it into an app.
    public let key: String

    public init(address: URL, key: String) {
        self.address = address
        self.key = key
    }
}

extension TwoStepSetup: WireModel {
    enum Field: String {
        case address = "qr_code_url"
        case key = "secret"
    }

    static let schemas = [WireSchema("apiserver.MFASetupResponse", [Field.address, .key])]

    init(_ data: JSONValue) throws(Failure) {
        // The app opens the address, so it must not lead anywhere else.
        guard let address = URL(string: data[Field.address].text), address.scheme?.lowercased() == "otpauth" else {
            throw .unexpected
        }
        self.address = address
        key = try data.needed(Field.key)
    }
}

/// The codes that sign in once each, without the authenticator app.
public struct BackupCodes: Sendable, Equatable, Confidential {
    public let list: [String]

    public init(_ list: [String]) {
        self.list = list
    }

    /// One code in each line.
    public var text: String { list.joined(separator: "\n") }
}

extension BackupCodes: WireModel {
    enum Field: String {
        case codes = "backup_codes"
    }

    static let schemas = [WireSchema("apiserver.MFAVerifyResponse", [Field.codes])]

    init(_ data: JSONValue) throws(Failure) {
        list = data[Field.codes].texts
        guard !list.isEmpty else { throw .unexpected }
    }
}

extension Connection {
    public func twoStepStatus() async throws -> TwoStepStatus {
        TwoStepStatus(try await api(SecondStep.status))
    }

    /// Begins the setup. The second step is on only after `turnOnTwoStep`.
    public func setUpTwoStep() async throws -> TwoStepSetup {
        try TwoStepSetup(try await api(SecondStep.setUp))
    }

    /// Finishes the setup with a first code. The server gives the backup codes only this time.
    public func turnOnTwoStep(code: Secret) async throws -> BackupCodes {
        try await backupCodes(SecondStep.turnOn, code)
    }

    /// Replaces the backup codes. The old ones stop working.
    public func newBackupCodes(code: Secret) async throws -> BackupCodes {
        try await backupCodes(SecondStep.newBackupCodes, code)
    }

    private func backupCodes(_ operation: APIOperation, _ code: Secret) async throws -> BackupCodes {
        do {
            return try BackupCodes(try await api(operation, body: ["code": .text(code.value)]))
        } catch Failure.invalidFields {
            throw Failure.wrongCode
        }
    }
}
