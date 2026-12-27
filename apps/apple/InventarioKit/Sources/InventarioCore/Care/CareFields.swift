import Foundation

/// What a person enters about a record. Which of the fields a record has depends on its kind.
public struct CareFields: Sendable, Equatable {
    /// The most code points that the server takes.
    private enum Limit {
        static let name = 200
        static let contact = 200
        static let notes = 1000
        static let link = 2048
    }

    /// Something that was entered and that the server would refuse.
    public enum Problem: Sendable {
        case cost, currency
    }

    public let kind: CareKind
    /// Who has the item, who repairs it, what to remind about, what to do, or what to buy.
    public var name = "" {
        didSet { name = name.cut(to: Limit.name) }
    }
    /// When the item is due back, or the day of the reminder or of the next maintenance.
    public var due: Day?
    /// When the item went away. It never changes later.
    public var start: Day?
    public var contact = "" {
        didSet { contact = contact.cut(to: Limit.contact) }
    }
    /// For a service record, what is wrong.
    public var notes = "" {
        didSet { notes = notes.cut(to: Limit.notes) }
    }
    /// The cost as it was typed. Blank when nobody has entered one.
    public var cost = ""
    public var currency = "" {
        didSet { currency = currency.uppercased().cut(to: 3) }
    }
    public var repeats = RepeatUnit.none
    /// How many days, weeks and so on are between two times, as it was typed. It has digits only.
    public var interval = "1" {
        didSet { interval = Self.count(interval, upTo: kind == .maintenance ? 36_500 : 999) ?? oldValue }
    }
    /// The days of notice that the person wants. `notices` are the ones that a reminder can have.
    private var wantedNotices: Set<Int> = [1, 7]
    /// Whether a schedule is on.
    public var isOn = true
    public var link = "" {
        didSet { link = link.cut(to: Limit.link) }
    }

    /// A new record.
    public init(_ kind: CareKind, today: Day, currency: String) {
        self.kind = kind
        self.currency = currency
        switch kind {
        case .loans, .services:
            start = today
        case .reminders:
            due = today
        case .maintenance:
            due = today + 180
            interval = "180"
        case .supplies:
            break
        }
    }

    /// The number in a text, without the zeros before it. Nil for one that is too large.
    private static func count(_ text: String, upTo most: Int) -> String? {
        let digits = text.filter { $0.isASCII && $0.isNumber }.drop { $0 == "0" }
        return digits.isEmpty ? "" : Int(digits).flatMap { $0 <= most ? String($0) : nil }
    }
}

// MARK: - What the form says

extension CareFields {
    /// Whether the person still has to enter something.
    public var isIncomplete: Bool {
        if name.isBlank { return true }
        return switch kind {
        case .loans, .services: false
        case .reminders: due == nil || repeats != .none && interval.isEmpty
        case .maintenance: due == nil || interval.isEmpty
        case .supplies: link.isBlank
        }
    }

    public var hasCost: Bool { kind == .services && !cost.isBlank }

    public var problem: Problem? {
        guard hasCost else { return nil }
        if Amount(cost) == nil { return .cost }
        return currency.wholeMatch(of: /[A-Z]{3}/) == nil ? .currency : nil
    }
}

// MARK: - The notice of a reminder

extension CareFields {
    /// The most days of notice that the server takes for one reminder.
    private static let mostNotices = 5

    /// The days of notice to choose from: the usual ones, and what the reminder has already.
    public var offeredNotices: [Int] { Set(ReminderNotice.days).union(wantedNotices).sorted() }

    /// How many days before its date the reminder tells about itself. The notice has to be shorter than the time
    /// between two dates, so with a daily reminder only the day itself is left.
    public var notices: Set<Int> {
        let possible = wantedNotices.filter(fits)
        return possible.isEmpty ? [0] : possible
    }

    /// Whether the choice of these days can be changed. A reminder has at least one notice.
    public func canChange(notice days: Int) -> Bool {
        notices.contains(days) ? notices.count > 1 : fits(days) && notices.count < Self.mostNotices
    }

    public mutating func change(notice days: Int) {
        guard canChange(notice: days) else { return }
        wantedNotices = notices.symmetricDifference([days])
    }

    /// Counts a month and a year as short as they can be, as the server does.
    private func fits(_ days: Int) -> Bool {
        let unit: Int? = switch repeats {
        case .none: nil
        case .day: 1
        case .week: 7
        case .month: 28
        case .year: 365
        }
        return unit.map { days < $0 * (Int(interval) ?? 1) } ?? true
    }
}

// MARK: - The server

extension CareFields {
    init(_ kind: CareKind, _ row: JSONValue) {
        self.kind = kind
        func day(_ text: String) -> Day? { Day(text, in: .current) }
        switch kind {
        case .loans:
            name = row[CareRecord.LoanField.name].text
            due = day(row[CareRecord.LoanField.due].text)
            start = day(row[CareRecord.LoanField.start].text)
            contact = row[CareRecord.LoanField.contact].text
            notes = row[CareRecord.LoanField.notes].text
        case .services:
            name = row[CareRecord.ServiceField.name].text
            due = day(row[CareRecord.ServiceField.due].text)
            start = day(row[CareRecord.ServiceField.start].text)
            contact = row[CareRecord.ServiceField.contact].text
            notes = row[CareRecord.ServiceField.notes].text
            readCost(row)
        case .reminders:
            name = row[CareRecord.ReminderField.name].text
            due = day(row[CareRecord.ReminderField.due].text)
            repeats = RepeatUnit(rawValue: row[CareRecord.ReminderField.repeats].text) ?? .none
            interval = String(row[CareRecord.ReminderField.interval].int ?? 1)
            wantedNotices = Set(row[CareRecord.ReminderField.notices].list.compactMap(\.int))
        case .maintenance:
            name = row[CareRecord.ScheduleField.name].text
            due = day(row[CareRecord.ScheduleField.due].text)
            interval = String(row[CareRecord.ScheduleField.interval].int ?? 1)
            notes = row[CareRecord.ScheduleField.notes].text
            isOn = row[CareRecord.ScheduleField.isOn].flag ?? true
        case .supplies:
            name = row[CareRecord.SupplyField.name].text
            link = row[CareRecord.SupplyField.link].text
            notes = row[CareRecord.SupplyField.notes].text
        }
    }

    /// A cost of zero without a currency means that nobody has entered one. With a currency the repair was free.
    private mutating func readCost(_ row: JSONValue) {
        currency = row[CareRecord.ServiceField.currency].text
        let amount = row[CareRecord.ServiceField.cost].text
        let isNone = currency.isBlank && JSONNumber(text: amount)?.decimal ?? 0 == 0
        cost = isNone ? "" : amount
    }

    /// The fields of a new record. What the person has left blank is missing, and a service record without a cost names
    /// no currency.
    var created: JSONObject {
        var fields = encoded.filter { !$1.isNull && $1 != "" }
        if !hasCost { Self.costNames.forEach { fields[$0] = nil } }
        return fields
    }

    /// Only what differs from `old`, so that somebody else's change to another field stays. A date that is gone is
    /// `null`.
    func changes(since old: CareFields) -> JSONObject {
        let before = old.encoded
        var changes = encoded.filter { name, value in before[name] != value }
        // The server takes the amount and the currency together only.
        if Self.costNames.contains(where: { changes[$0] != nil }) { sentCost.forEach { changes[$0] = $1 } }
        return changes
    }

    /// The cost, as the server takes it for a record that exists. Zero without a currency takes it away.
    var sentCost: JSONObject {
        let amount = hasCost ? Amount(cost) : nil
        return [
            CareRecord.ServiceField.cost.rawValue: amount.map { .text($0.sent) } ?? 0,
            CareRecord.ServiceField.currency.rawValue: .text(amount == nil ? "" : currency)
        ]
    }

    private static let costNames = [CareRecord.ServiceField.cost, .currency].map(\.rawValue)

    private var encoded: JSONObject {
        func date(_ day: Day?) -> JSONValue { day.map { .text($0.text) } ?? .null }
        let count = JSONValue.number(JSONNumber(Int(interval) ?? 1))
        switch kind {
        case .loans:
            return object([
                (CareRecord.LoanField.name, .text(name.trimmed)), (.due, date(due)), (.start, date(start)),
                (.contact, .text(contact.trimmed)), (.notes, .text(notes.trimmed))
            ])
        case .services:
            var fields = object([
                (CareRecord.ServiceField.name, .text(name.trimmed)), (.notes, .text(notes.trimmed)),
                (.start, date(start)), (.due, date(due)), (.contact, .text(contact.trimmed))
            ])
            sentCost.forEach { fields[$0] = $1 }
            return fields
        case .reminders:
            let days = notices.sorted(by: >).map { JSONValue.number(JSONNumber($0)) }
            return object([
                (CareRecord.ReminderField.name, .text(name.trimmed)), (.due, date(due)),
                (.repeats, .text(repeats.rawValue)), (.interval, count), (.notices, .list(days))
            ])
        case .maintenance:
            return object([
                (CareRecord.ScheduleField.name, .text(name.trimmed)), (.interval, count), (.due, date(due)),
                (.notes, .text(notes.trimmed)), (.isOn, .flag(isOn))
            ])
        case .supplies:
            return object([
                (CareRecord.SupplyField.name, .text(name.trimmed)), (.link, .text(link.trimmed)),
                (.notes, .text(notes.trimmed))
            ])
        }
    }

    private func object<Field: RawRepresentable<String>>(_ fields: [(Field, JSONValue)]) -> JSONObject {
        var object = JSONObject()
        for (field, value) in fields { object[field.rawValue] = value }
        return object
    }
}
