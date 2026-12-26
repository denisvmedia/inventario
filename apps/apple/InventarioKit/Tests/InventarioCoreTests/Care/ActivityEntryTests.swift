import Foundation
import Testing

@testable import InventarioCore

@Suite(.timeLimit(.minutes(5)))
struct ActivityEntryTests {
    private let home = Inventory.sample("home")
    private let today = Day("2026-12-26") ?? .today()

    // MARK: - Late

    private func record(_ kind: CareKind, _ row: JSONValue) throws -> CareRecord {
        var object = row.object
        object["id"] = "r1"
        return try CareRecord(kind, .object(object))
    }

    @Test
    func aRecordIsLateFromTheDayAfterItsDate() throws {
        let loan = try record(.loans, ["due_back_at": "2026-12-26"])
        #expect(!loan.isLate(on: today))
        #expect(loan.isLate(on: today + 1))
        #expect(try !record(.loans, [:]).isLate(on: today))
        #expect(try record(.services, ["expected_return_at": "2026-12-25"]).isLate(on: today))
        #expect(try record(.reminders, ["due_on": "2026-12-25"]).isLate(on: today))
        #expect(try !record(.supplies, ["next_due_at": "2026-12-25"]).isLate(on: today))
    }

    @Test
    func whatIsBackIsNotLate() throws {
        let loan = try record(.loans, ["due_back_at": "2026-12-20", "returned_at": "2026-12-24"])
        #expect(!loan.isOpen)
        #expect(!loan.isLate(on: today))
        #expect(loan.finished == Day("2026-12-24"))
    }

    @Test
    func aPausedScheduleIsNotLate() throws {
        #expect(try record(.maintenance, ["next_due_at": "2026-12-01", "enabled": true]).isLate(on: today))
        #expect(try !record(.maintenance, ["next_due_at": "2026-12-01", "enabled": false]).isLate(on: today))
    }

    @Test
    func aReminderThatRepeatsIsDueOnItsNextDay() throws {
        let reminder = try record(.reminders, ["due_on": "2020-01-10", "next_occurrence": "2027-01-10"])
        #expect(reminder.due == Day("2027-01-10"))
        #expect(!reminder.isLate(on: today))
        #expect(reminder.fields.due == Day("2020-01-10"))
    }

    // MARK: - The lists

    @Test
    func aHiddenSectionTakesItsListsAway() {
        #expect(Activity.shown(hiding: []) == [.upcoming, .loans, .services, .maintenance, .warranties])
        #expect(Activity.shown(hiding: [.upcoming]) == [.loans, .services, .maintenance, .warranties])
        #expect(Activity.shown(hiding: [.loans]) == [.upcoming, .maintenance, .warranties])
        #expect(Activity.shown(hiding: [.maintenance]) == [.upcoming, .loans, .services, .warranties])
        #expect(Activity.shown(hiding: [.warranties]) == [.upcoming, .loans, .services, .maintenance])
        #expect(Activity.shown(hiding: [.upcoming, .loans, .maintenance]) == [.warranties])
        #expect(Activity.shown(hiding: Set(InventorySection.allCases)) == [.loans])
    }

    @Test(arguments: [
        (Activity.loans, "overdue", "loans?page=2&per_page=30&include=covers&state=overdue"),
        (.services, "completed", "services?page=2&per_page=30&include=covers&state=completed"),
        (.maintenance, "", "maintenance?page=2&per_page=30&include=covers"),
        (.upcoming, "60", "upcoming?days=60&include=covers")
    ])
    func eachListHasItsSource(part: Activity, filter: String, target: String) async throws {
        let server = try await StubServer { _ in .json(#"{"data": null, "meta": {"total": 61}}"#) }

        let page = try await Connection.sample(server).entries(of: part, filter, in: home, page: 2)

        #expect(server.targets == ["GET /api/v1/g/home/\(target)"])
        #expect(page.hasMore == (part != .upcoming))
        #expect(page.entries.isEmpty)
    }

    @Test
    func warrantiesComeFromTheItems() async throws {
        let server = try await StubServer { _ in
            .json(
                """
                {"data": [{"id": "i1", "attributes": {"name": "Camera", "warranty_expires_at": "2027-01-05"}}],
                 "meta": {"commodities": 31, "total_pages": 2}}
                """
            )
        }

        let page = try await Connection.sample(server).entries(of: .warranties, "expiring", in: home, page: 1)

        let target = try #require(server.targets.first)
        #expect(target.hasPrefix("GET /api/v1/g/home/commodities?"))
        for part in ["warranty_status=expiring", "sort=warranty_expires_at", "include_inactive=false", "page=1"] {
            #expect(target.contains(part), "\(part)")
        }
        #expect(page.hasMore)
        let entry = try #require(page.entries.first)
        #expect(entry.event == .warranty(.expiring))
        #expect(entry.day == Day("2027-01-05"))
        #expect(entry.item.name == "Camera")
    }

    @Test
    func aRowOfAListNamesItsItem() async throws {
        let server = try await StubServer { _ in
            .json(
                """
                {"data": [
                  {"id": "l1", "commodity_id": "i1", "borrower_name": "Anna", "due_back_at": "2026-12-20",
                   "commodity": {"id": "i1", "name": "Camera", "type": "electronics",
                    "cover": {"file_id": "f1", "thumbnails": {"small": "/small"}}}},
                  {"id": "l2", "commodity_id": "i2", "borrower_name": "Boris", "due_back_at": "2026-12-20",
                   "returned_at": "2026-12-24"}
                 ], "meta": {"total": 30, "loans": 2}}
                """
            )
        }

        let page = try await Connection.sample(server).entries(of: .loans, "open", in: home, page: 1)

        #expect(!page.hasMore)
        let (first, second) = (page.entries[0], page.entries[1])
        #expect(first.item.name == "Camera")
        #expect(first.item.cover?.fileID == "f1")
        #expect(first.record?.fields.name == "Anna")
        #expect(first.isLate(on: today))
        #expect(second.item.id == "i2")
        #expect(second.day == Day("2026-12-24"))
        #expect(!second.isLate(on: today))
    }

    @Test
    func whatComesNextIsOfSeveralKinds() async throws {
        let kinds = ["loan", "maintenance", "reminder", "warranty", "birthday"]
        let rows = kinds.map { kind in
            """
            {"kind": "\(kind)", "source_id": "1", "title": "About \(kind)", "date": "2026-12-25",
             "commodity": {"id": "i1", "name": "Camera"}}
            """
        }
        let server = try await StubServer { _ in .json(#"{"data": [\#(rows.joined(separator: ","))]}"#) }

        let entries = try await Connection.sample(server).entries(of: .upcoming, "30", in: home, page: 1).entries

        #expect(Set(entries.map(\.id)).count == 5)
        #expect(entries.map { $0.record?.kind } == [.loans, .maintenance, .reminders, nil, nil])
        let names = entries.compactMap { $0.record?.fields.name }
        #expect(names == ["About loan", "About maintenance", "About reminder"])
        #expect(entries.map { $0.isLate(on: today) } == [true, true, true, false, false])
        #expect(entries[3].event == .warranty(nil))
        #expect(entries[4].event == .other("About birthday"))
        #expect(entries[0].record?.id == "1")
    }
}
