/// A switch for the emails of the server.
public enum EmailSwitch: String, CaseIterable, Sendable {
    /// All emails together.
    case all = "notifications.channel.email"
    case warranties = "notifications.warranty_expiry"
    case maintenance = "notifications.maintenance_reminder"
    case loans = "notifications.loan_reminder"
    case reminders = "notifications.item_reminder"
    case summary = "notifications.weekly_digest"

    /// How many days before an event the server writes. Nil for emails that have a time of their own.
    public var leadTime: LeadTime? {
        switch self {
        case .warranties: .warranties
        case .maintenance: .maintenance
        case .loans: .loans
        case .all, .reminders, .summary: nil
        }
    }

    fileprivate var field: EmailSettings.Field {
        switch self {
        case .all: .all
        case .warranties: .warranties
        case .maintenance: .maintenance
        case .loans: .loans
        case .reminders: .reminders
        case .summary: .summary
        }
    }
}

/// How many days before an event the server writes.
public enum LeadTime: String, CaseIterable, Sendable {
    case warranties = "notifications.warranty_lead_times"
    case maintenance = "notifications.maintenance_lead_times"
    case loans = "notifications.loan_lead_time"

    /// How many numbers there can be.
    public var most: Int { self == .loans ? 1 : 5 }
    /// The largest number that the server takes (`go/models/settings.go`).
    public var longest: Int { self == .loans ? 60 : 365 }

    /// The numbers in a text, with commas or spaces between them, and each only once. A blank text has none, and then
    /// the server decides. Nil when something else is in the text, or a number that the server does not take.
    public func days(in text: String) -> [Int]? {
        var days: [Int] = []
        for part in text.split(whereSeparator: { ",;".contains($0) || $0.isWhitespace }) {
            guard let day = Int(part), (1...longest).contains(day) else { return nil }
            if !days.contains(day) { days.append(day) }
        }
        return days.count <= most ? days : nil
    }

    fileprivate var field: EmailSettings.Field {
        switch self {
        case .warranties: .warrantyDays
        case .maintenance: .maintenanceDays
        case .loans: .loanDays
        }
    }

    fileprivate func value(of days: [Int]) -> JSONValue {
        let days = days.map { JSONValue.number(JSONNumber($0)) }
        return self == .loans ? days.first ?? .null : .list(days)
    }
}

/// About what the server writes to the person. It is the same for all their inventories.
public struct EmailSettings: Sendable, Equatable {
    private let switches: [EmailSwitch: Bool]
    private let leadTimes: [LeadTime: [Int]]

    public init(switches: [EmailSwitch: Bool] = [:], leadTimes: [LeadTime: [Int]] = [:]) {
        self.switches = switches
        self.leadTimes = leadTimes
    }

    /// Without an answer of the server, everything is on but the weekly summary, as it is for a new account.
    public func isOn(_ email: EmailSwitch) -> Bool { switches[email] ?? (email != .summary) }

    /// Empty when the server decides.
    public func days(_ time: LeadTime) -> [Int] { leadTimes[time] ?? [] }
}

extension EmailSettings: WireModel {
    enum Field: String, CaseIterable {
        case all = "notificationsChannelEmail"
        case warranties = "notificationsWarrantyExpiry"
        case maintenance = "notificationsMaintenanceReminder"
        case loans = "notificationsLoanReminder"
        case reminders = "notificationsItemReminder"
        case summary = "notificationsWeeklyDigest"
        case warrantyDays = "notificationsWarrantyLeadTimes"
        case maintenanceDays = "notificationsMaintenanceLeadTimes"
        case loanDays = "notificationsLoanLeadTime"
    }

    static let schemas = [WireSchema("models.SettingsObject", Field.allCases)]

    init(_ data: JSONValue) {
        var switches: [EmailSwitch: Bool] = [:]
        for email in EmailSwitch.allCases { switches[email] = data[email.field].flag }
        var leadTimes: [LeadTime: [Int]] = [:]
        for time in LeadTime.allCases {
            let value = data[time.field]
            leadTimes[time] = value.int.map { [$0] } ?? value.list.compactMap(\.int)
        }
        self.init(switches: switches, leadTimes: leadTimes)
    }
}

extension Connection {
    /// The server keeps the settings for the account, but it wants to be asked in an inventory.
    public func emailSettings(in inventory: Inventory) async throws -> EmailSettings {
        EmailSettings(try await api(EmailChoices.read, inventory.slug))
    }

    public func turn(_ email: EmailSwitch, on isOn: Bool, in inventory: Inventory) async throws -> EmailSettings {
        try await change(email.rawValue, to: ["value": .flag(isOn)], in: inventory)
    }

    /// Without `days` the server decides again.
    public func set(_ time: LeadTime, to days: [Int], in inventory: Inventory) async throws -> EmailSettings {
        // The server takes back a value only for a bare null.
        try await change(
            time.rawValue, to: days.isEmpty ? .null : ["value": time.value(of: days)], in: inventory
        )
    }

    private func change(_ field: String, to body: JSONValue, in inventory: Inventory) async throws -> EmailSettings {
        EmailSettings(try await api(EmailChoices.change, inventory.slug, field, body: body))
    }
}
