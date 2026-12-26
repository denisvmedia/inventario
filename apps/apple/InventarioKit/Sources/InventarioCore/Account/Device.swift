import Foundation

/// A place where the account is signed in.
public struct Device: Sendable, Equatable, Identifiable, Confidential {
    public let id: String
    /// Such as "Safari, iPhone". Blank when the server knows nothing about the device.
    public let name: String
    /// Whether this app is signed in there.
    public let isThisOne: Bool
    public let signedIn: Date?
    public let address: String

    public init(id: String, name: String, isThisOne: Bool, signedIn: Date?, address: String) {
        self.id = id
        self.name = name
        self.isThisOne = isThisOne
        self.signedIn = signedIn
        self.address = address
    }
}

extension Device: WireModel {
    enum Field: String {
        case id
        case agent = "user_agent"
        case isCurrent = "is_current"
        case created = "created_at"
        case address = "ip_address"
    }

    enum ListField: String {
        case sessions
    }

    static let schemas = [
        WireSchema("apiserver.SessionView", [Field.id, .agent, .isCurrent, .created, .address]),
        WireSchema("apiserver.SessionsListResponse", [ListField.sessions])
    ]

    init(_ row: JSONValue) throws(Failure) {
        self.init(
            id: try row.needed(Field.id), name: DeviceName.of(agent: row[Field.agent].text),
            isThisOne: row[Field.isCurrent].flag ?? false, signedIn: row[Field.created].moment,
            address: row[Field.address].text
        )
    }
}

/// Names a device by what its browser or its app says about itself.
public enum DeviceName {
    private static let longest = 60

    /// The first one that is in the text counts, because most browsers name others, too.
    private static let programs = [
        ("Inventario", "Inventario"), ("okhttp", "Inventario Android"), ("Edg/", "Edge"), ("EdgA/", "Edge"),
        ("EdgiOS/", "Edge"), ("OPR/", "Opera"), ("Firefox/", "Firefox"), ("FxiOS/", "Firefox"), ("CriOS/", "Chrome"),
        ("Chrome/", "Chrome"), ("Safari/", "Safari")
    ]
    private static let systems = [
        ("Android", "Android"), ("iPhone", "iPhone"), ("iPad", "iPad"), ("Windows", "Windows"),
        ("Mac OS X", "macOS"), ("Linux", "Linux")
    ]

    public static func of(agent: String) -> String {
        func first(_ names: [(sign: String, name: String)]) -> String? {
            names.first { agent.contains($0.sign) }?.name
        }
        let program = first(programs)
        let system = first(systems).flatMap { program?.contains($0) == true ? nil : $0 }
        let name = [program, system].compactMap(\.self).joined(separator: ", ")
        return name.isEmpty ? agent.cut(to: longest) : name
    }
}

/// Something that happened to the ways into the account.
public struct SignInEvent: Sendable, Equatable, Identifiable, Confidential {
    public enum Kind: Sendable, Equatable, CaseIterable {
        case signedIn, wrongPassword, wrongCode
        /// The server has asked for the code of the second step.
        case codeAsked
        /// There were too many attempts.
        case locked
        /// The account is blocked, or waits for an administrator.
        case notActive
        case emailUnconfirmed
        /// The server of another organization was asked.
        case otherOrganization
        /// An administrator of the server has turned the second step off.
        case twoStepReset
        /// An account of a provider was connected.
        case accountConnected
        /// A newer server has more events.
        case unknown
    }

    public let id: String
    public let kind: Kind
    public let time: Date?
    public let device: String
    public let address: String

    public init(id: String, kind: Kind, time: Date?, device: String, address: String) {
        self.id = id
        self.kind = kind
        self.time = time
        self.device = device
        self.address = address
    }
}

extension SignInEvent: WireModel {
    enum Field: String {
        case id, outcome
        case time = "created_at"
        case agent = "user_agent"
        case address = "ip_address"
    }

    enum ListField: String {
        case events
    }

    static let schemas = [
        WireSchema("apiserver.LoginEventView", [Field.id, .outcome, .time, .agent, .address]),
        WireSchema("apiserver.LoginHistoryResponse", [ListField.events])
    ]

    init(_ row: JSONValue) throws(Failure) {
        let kind: Kind = switch row[Field.outcome].text {
        case "ok": .signedIn
        case "bad_password": .wrongPassword
        case "bad_mfa": .wrongCode
        case "mfa_required": .codeAsked
        case "account_locked": .locked
        case "account_disabled": .notActive
        case "email_not_verified": .emailUnconfirmed
        case "tenant_mismatch": .otherOrganization
        case "mfa_admin_reset": .twoStepReset
        case "identity_linked": .accountConnected
        default: .unknown
        }
        self.init(
            id: try row.needed(Field.id), kind: kind, time: row[Field.time].moment,
            device: DeviceName.of(agent: row[Field.agent].text), address: row[Field.address].text
        )
    }
}

extension Connection {
    /// Where the account is signed in, with this app first.
    public func devices() async throws -> [Device] {
        let devices = try await api(Devices.list)[Device.ListField.sessions].list.map { try Device($0) }
        return devices.filter(\.isThisOne) + devices.filter { !$0.isThisOne }
    }

    public func signOut(_ device: Device.ID) async throws {
        do {
            _ = try await api(Devices.signOut, device)
        } catch Failure.missing {
            // It has signed out by itself.
        }
    }

    /// Signs out every device but this one.
    public func signOutOthers(keeping device: Device.ID) async throws {
        _ = try await api(Devices.signOutOthers, query: [URLQueryItem(name: "keep_id", value: device)])
    }

    /// The last sign-ins, with the newest one first.
    public func signInHistory() async throws -> [SignInEvent] {
        try await api(Devices.history)[SignInEvent.ListField.events].list.map { try SignInEvent($0) }
    }
}
