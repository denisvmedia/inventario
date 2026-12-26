import Foundation
import Testing

@testable import InventarioCore

/// What becomes of the entries of a form.
struct CareFieldsTests {
    private let today = Day("2026-12-26") ?? .today()

    private func fields(_ kind: CareKind, _ change: (inout CareFields) -> Void = { _ in }) -> CareFields {
        var fields = CareFields(kind, today: today, currency: "EUR")
        fields.name = "Something"
        change(&fields)
        return fields
    }

    private func stored(_ kind: CareKind, _ row: JSONValue) -> CareFields { CareFields(kind, row) }

    // MARK: - A new record

    @Test
    func aNewLoanLeavesOutWhatIsBlank() {
        #expect(fields(.loans).created == ["borrower_name": "Something", "lent_at": "2026-12-26"])

        let whole = fields(.loans) {
            $0.name = " Anna "
            $0.due = today + 5
            $0.contact = "anna@example.org"
            $0.notes = " With the bag\n"
        }
        #expect(
            whole.created == [
                "borrower_name": "Anna", "due_back_at": "2026-12-31", "lent_at": "2026-12-26",
                "borrower_contact": "anna@example.org", "borrower_note": "With the bag"
            ]
        )
    }

    @Test
    func aNewServiceRecordNamesACurrencyOnlyWithACost() {
        #expect(fields(.services).created == ["provider_name": "Something", "sent_at": "2026-12-26"])

        let whole = fields(.services) {
            $0.notes = "Squeaks"
            $0.due = today + 1
            $0.cost = "10,5"
            $0.currency = "czk"
        }
        #expect(
            whole.created == [
                "provider_name": "Something", "reason": "Squeaks", "sent_at": "2026-12-26",
                "expected_return_at": "2026-12-27", "cost_amount": "10.5", "cost_currency": "CZK"
            ]
        )
    }

    @Test
    func aReminderNamesItsNoticesFromTheLargest() {
        let reminder = fields(.reminders) {
            $0.repeats = .year
            $0.interval = "2"
            $0.change(notice: 30)
            $0.change(notice: 1)
        }
        #expect(
            reminder.created == [
                "title": "Something", "due_on": "2026-12-26", "repeat_unit": "year", "repeat_interval": 2,
                "remind_days_before": [30, 7]
            ]
        )
        #expect(fields(.reminders).created["remind_days_before"] == [7, 1])
        #expect(fields(.reminders).created["repeat_interval"] == 1)
    }

    @Test
    func newMaintenanceIsDueInHalfAYear() {
        #expect(
            fields(.maintenance).created == [
                "title": "Something", "interval_days": 180, "next_due_at": "2027-06-24", "enabled": true
            ]
        )
    }

    @Test
    func aNewSupplyHasALink() {
        let supply = fields(.supplies) { $0.link = " https://shop.example.org/filter " }
        #expect(supply.created == ["label": "Something", "url": "https://shop.example.org/filter"])
    }

    // MARK: - A change

    @Test
    func aChangeSendsOnlyWhatDiffers() {
        let old = stored(
            .loans,
            [
                "borrower_name": "Anna", "due_back_at": "2026-12-31", "lent_at": "2026-12-01", "borrower_note": "Bag"
            ]
        )
        var new = old
        #expect(new.changes(since: old) == [:])
        new.due = nil
        #expect(new.changes(since: old) == ["due_back_at": nil])
        new.notes = ""
        new.name = "Boris"
        #expect(new.changes(since: old) == ["borrower_name": "Boris", "due_back_at": nil, "borrower_note": ""])
    }

    /// The server refuses one without the other.
    @Test
    func theCostAndItsCurrencyChangeTogether() {
        let old = stored(.services, ["provider_name": "Fixers", "cost_amount": "100.50", "cost_currency": "EUR"])
        #expect(old.cost == "100.50")

        var new = old
        new.currency = "CZK"
        #expect(new.changes(since: old) == ["cost_amount": "100.50", "cost_currency": "CZK"])
        new = old
        new.cost = " "
        #expect(new.changes(since: old) == ["cost_amount": 0, "cost_currency": ""])
        #expect(new.problem == nil)
    }

    @Test
    func aCostOfZeroIsBlankUnlessItNamesACurrency() {
        #expect(stored(.services, ["cost_amount": 0, "cost_currency": ""]).cost.isEmpty)
        #expect(stored(.services, ["cost_amount": "0.00"]).cost.isEmpty)
        #expect(stored(.services, [:]).cost.isEmpty)
        #expect(stored(.services, ["cost_amount": 0, "cost_currency": "EUR"]).cost == "0")
    }

    @Test
    func aPausedScheduleSendsItsSwitch() {
        let old = stored(
            .maintenance, ["title": "Oil", "interval_days": 90, "next_due_at": "2027-01-01", "enabled": true]
        )
        var new = old
        new.isOn = false
        new.interval = "30"
        #expect(new.changes(since: old) == ["enabled": false, "interval_days": 30])
    }

    // MARK: - What a field takes

    @Test
    func aTextEndsAtTheLimitOfTheServer() {
        let long = String(repeating: "ž", count: 3000)
        let fields = fields(.supplies) {
            $0.name = long
            $0.contact = long
            $0.notes = long
            $0.link = long
        }
        #expect([fields.name, fields.contact, fields.notes, fields.link].map(\.count) == [200, 200, 1000, 2048])
    }

    @Test(arguments: [
        (CareKind.maintenance, "30 days", "30"), (.maintenance, "007", "7"), (.maintenance, "0", ""),
        (.maintenance, "", ""), (.maintenance, "36500", "36500"), (.maintenance, "36501", "180"),
        (.maintenance, "99999999999999999999", "180"), (.reminders, "999", "999"), (.reminders, "1000", "1")
    ])
    func anIntervalIsAWholeNumberFromOne(kind: CareKind, typed: String, taken: String) {
        #expect(fields(kind) { $0.interval = typed }.interval == taken)
    }

    @Test
    func aFormIsCompleteWithItsRequiredFields() {
        for kind in CareKind.allCases {
            #expect(CareFields(kind, today: today, currency: "EUR").isIncomplete)
            #expect(fields(kind) { $0.name = " \n" }.isIncomplete)
            #expect(fields(kind).isIncomplete == (kind == .supplies))
        }
        #expect(fields(.maintenance) { $0.interval = "" }.isIncomplete)
        // Nobody sees the number of a reminder that does not repeat.
        #expect(!fields(.reminders) { $0.interval = "" }.isIncomplete)
        #expect(
            fields(.reminders) {
                $0.interval = ""
                $0.repeats = .week
            }.isIncomplete
        )
    }

    @Test
    func aCostNeedsAnAmountAndACurrency() {
        #expect(fields(.services) { $0.cost = "ten" }.problem == .cost)
        #expect(fields(.services) { $0.cost = "-1" }.problem == .cost)
        #expect(
            fields(.services) {
                $0.cost = "10"
                $0.currency = "EU"
            }.problem == .currency
        )
        #expect(fields(.services) { $0.currency = "" }.problem == nil)
        #expect(fields(.services) { $0.cost = "0" }.problem == nil)
    }

    // MARK: - The notice of a reminder

    @Test
    func aNoticeIsShorterThanTheTimeBetweenTwoDates() {
        var reminder = fields(.reminders)
        #expect(reminder.notices == [1, 7])
        reminder.repeats = .week
        #expect(reminder.notices == [1])
        #expect(!reminder.canChange(notice: 7))
        #expect(reminder.canChange(notice: 3))
        reminder.interval = "2"
        #expect(reminder.notices == [1, 7])
        reminder.interval = "1"
        reminder.repeats = .day
        #expect(reminder.notices == [0])
        reminder.repeats = .month
        #expect(reminder.notices == [1, 7])
        #expect(!reminder.canChange(notice: 30))
    }

    @Test
    func aReminderHasOneToFiveNotices() {
        var reminder = fields(.reminders)
        reminder.change(notice: 1)
        #expect(!reminder.canChange(notice: 7))
        reminder.change(notice: 7)
        #expect(reminder.notices == [7])
        for days in [0, 1, 3, 14] { reminder.change(notice: days) }
        #expect(reminder.notices.count == 5)
        #expect(!reminder.canChange(notice: 30))
        #expect(reminder.canChange(notice: 0))
    }

    @Test
    func aNoticeFromAnotherAppStaysInTheChoice() {
        let reminder = stored(.reminders, ["title": "Passport", "repeat_unit": "none", "remind_days_before": [60, 7]])
        #expect(reminder.offeredNotices == [0, 1, 3, 7, 14, 30, 60])
        #expect(reminder.notices == [7, 60])
    }
}
