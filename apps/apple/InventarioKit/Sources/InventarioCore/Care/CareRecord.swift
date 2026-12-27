import Foundation

/// A loan, a stay in service, a reminder, a maintenance schedule or a supply of an item.
public struct CareRecord: Sendable, Equatable, Identifiable {
    public let id: String
    public let kind: CareKind
    public let fields: CareFields
    /// Whether the item is still away. The other kinds have no end.
    public let isOpen: Bool
    /// When the item came back.
    public let finished: Day?
    /// The next day of a reminder that repeats.
    private let next: Day?

    /// When something is due.
    public var due: Day? { next ?? fields.due }

    /// Whether its day has passed. `today` is the day in UTC, which the server compares with, too.
    public func isLate(on today: Day) -> Bool {
        guard isOpen, let due else { return false }
        return switch kind {
        case .loans, .services, .reminders: due < today
        case .maintenance: fields.isOn && due < today
        case .supplies: false
        }
    }
}

extension CareRecord: WireModel {
    enum LoanField: String, CaseIterable {
        case name = "borrower_name"
        case due = "due_back_at"
        case start = "lent_at"
        case contact = "borrower_contact"
        case notes = "borrower_note"
        case finished = "returned_at"
    }

    enum ServiceField: String, CaseIterable {
        case name = "provider_name"
        case due = "expected_return_at"
        case start = "sent_at"
        case contact = "provider_contact"
        case notes = "reason"
        case cost = "cost_amount"
        case currency = "cost_currency"
        case finished = "returned_at"
    }

    enum ReminderField: String, CaseIterable {
        case name = "title"
        case due = "due_on"
        case next = "next_occurrence"
        case repeats = "repeat_unit"
        case interval = "repeat_interval"
        case notices = "remind_days_before"
    }

    enum ScheduleField: String, CaseIterable {
        case notes
        case name = "title"
        case due = "next_due_at"
        case interval = "interval_days"
        case isOn = "enabled"
    }

    enum SupplyField: String, CaseIterable {
        case notes
        case name = "label"
        case link = "url"
    }

    static let schemas = [
        WireSchema("models.CommodityLoan", LoanField.allCases),
        WireSchema("jsonapi.CommodityLoanListItem", LoanField.allCases),
        WireSchema("models.CommodityService", ServiceField.allCases),
        WireSchema("jsonapi.CommodityServiceListItem", ServiceField.allCases),
        WireSchema("jsonapi.CommodityReminderView", ReminderField.allCases),
        WireSchema("models.MaintenanceSchedule", ScheduleField.allCases),
        WireSchema("jsonapi.MaintenanceScheduleListItem", ScheduleField.allCases),
        WireSchema("models.SupplyLink", SupplyField.allCases)
    ]

    init(_ kind: CareKind, _ row: JSONValue) throws(Failure) {
        id = try row.needed("id")
        self.kind = kind
        fields = CareFields(kind, row)
        // Both kinds that end have the same name for it.
        let end = row[LoanField.finished].text
        isOpen = end.isBlank
        finished = Day(end, in: .current)
        next = kind == .reminders ? Day(row[ReminderField.next].text, in: .current) : nil
    }

    /// What a list knows of an open record that it only names.
    init(_ kind: CareKind, id: String, name: String, due: Day?) {
        self.id = id
        self.kind = kind
        var fields = CareFields(kind, .null)
        fields.name = name
        fields.due = due
        // The list does not say how often it repeats.
        fields.interval = ""
        self.fields = fields
        isOpen = true
        finished = nil
        next = nil
    }
}

/// The end of a loan or of a stay in service, or maintenance that was done.
public struct CareFinish: Sendable, Equatable {
    public let record: CareRecord
    public var day: Day
    /// What the repair has cost, in `fields.cost` and `fields.currency`. The other fields stay as they are.
    public var fields: CareFields

    /// `currency` is the usual one, for a record without a cost.
    public init(_ record: CareRecord, today: Day, currency: String) {
        self.record = record
        day = today
        fields = record.fields
        if fields.currency.isBlank { fields.currency = currency }
    }

    /// Whether the person has entered another cost than the record has.
    public var changesCost: Bool { record.kind == .services && fields.sentCost != record.fields.sentCost }

    var sent: JSONObject {
        var attributes: JSONObject = [record.kind == .maintenance ? "done_at" : "returned_at": .text(day.text)]
        if changesCost { fields.sentCost.forEach { attributes[$0] = $1 } }
        return attributes
    }
}
