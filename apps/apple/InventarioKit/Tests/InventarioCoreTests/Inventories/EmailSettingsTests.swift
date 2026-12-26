import Foundation
import Testing

@testable import InventarioCore

@Suite(.timeLimit(.minutes(5)))
struct EmailSettingsTests {
    private let home = Inventory.sample("home")

    @Test
    func theServerTellsTheSwitchesAndTheDays() async throws {
        let server = try await StubServer { _ in
            .json("""
                {"theme": "dark", "notificationsChannelEmail": false, "notificationsLoanReminder": false,
                 "notificationsWeeklyDigest": true, "notificationsWarrantyLeadTimes": [90, 30],
                 "notificationsLoanLeadTime": 14}
                """)
        }

        let settings = try await Connection.sample(server).emailSettings(in: home)

        #expect(server.targets == ["GET /api/v1/g/home/settings"])
        #expect(EmailSwitch.allCases.filter(settings.isOn) == [.warranties, .maintenance, .reminders, .summary])
        #expect(LeadTime.allCases.map(settings.days) == [[90, 30], [], [14]])
    }

    /// The defaults of the server for an account that has changed nothing.
    @Test
    func onlyTheSummaryIsOffAtFirst() {
        #expect(EmailSwitch.allCases.filter { !EmailSettings().isOn($0) } == [.summary])
    }

    @Test
    func aSwitchIsSavedByTheNameOfItsField() async throws {
        let server = try await StubServer { _ in .json(#"{"notificationsWeeklyDigest": true}"#) }

        let new = try await Connection.sample(server).turn(.summary, on: true, in: home)

        #expect(server.targets == ["PATCH /api/v1/g/home/settings/notifications.weekly_digest"])
        #expect(try server.sent(0).text == #"{"value":true}"#)
        #expect(new.isOn(.summary))
    }

    /// The loans have one number. The server takes a value back only for a bare null.
    @Test(arguments: [
        (LeadTime.warranties, [30, 7], "warranty_lead_times", #"{"value":[30,7]}"#),
        (.maintenance, [21], "maintenance_lead_times", #"{"value":[21]}"#),
        (.loans, [3], "loan_lead_time", #"{"value":3}"#),
        (.warranties, [], "warranty_lead_times", "null"), (.loans, [], "loan_lead_time", "null")
    ])
    func theDaysHaveTheFormOfTheirField(time: LeadTime, days: [Int], field: String, body: String) async throws {
        let server = try await StubServer { _ in .json("{}") }

        _ = try await Connection.sample(server).set(time, to: days, in: home)

        #expect(server.targets == ["PATCH /api/v1/g/home/settings/notifications.\(field)"])
        #expect(try server.sent(0).text == body)
    }

    @Test(arguments: [
        ("30, 7, 1", [30, 7, 1]), ("30 7 1", [30, 7, 1]), ("30,7;1", [30, 7, 1]), (" 365 ", [365]),
        ("7, 7, 1", [7, 1]), ("1,1,2,3,4,5", [1, 2, 3, 4, 5]), ("", []), (" , ", []), ("1,2,3,4,5,6", nil), ("0", nil),
        ("366", nil), ("-3", nil), ("7.5", nil), ("soon", nil), ("7, soon", nil), ("99999999999999999999", nil)
    ] as [(String, [Int]?)])
    func theDaysAreReadFromAText(text: String, days: [Int]?) {
        #expect(LeadTime.warranties.days(in: text) == days)
    }

    /// The server has another limit for loans.
    @Test(arguments: [("60", [60]), ("61", nil), ("3, 1", nil), ("3 3", [3]), ("", [])] as [(String, [Int]?)])
    func loansHaveOneNumberOfDays(text: String, days: [Int]?) {
        #expect(LeadTime.loans.days(in: text) == days)
    }

    /// A number that the server refuses must not leave the form.
    @Test(arguments: [
        ("LoanReminderMaxLeadDays", "settings.go", LeadTime.loans.longest),
        ("ReminderMaxLeadDays", "commodity_reminder.go", LeadTime.warranties.longest),
        ("ReminderMaxLeadTimes", "commodity_reminder.go", LeadTime.warranties.most)
    ])
    func theLimitsAreThoseOfTheServer(name: String, file: String, limit: Int) throws {
        let source = URL(filePath: #filePath).appending(path: "../../../../../../../go/models/\(file)").standardized
        let text = try String(contentsOf: source, encoding: .utf8)
        let value = try Regex(#"\b\#(name) = (\d+)"#, as: (Substring, Substring).self)
        #expect(try value.firstMatch(in: text).map { Int($0.1) } == limit)
    }
}
