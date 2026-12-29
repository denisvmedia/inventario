import Foundation
import Testing

@testable import InventarioApp
@testable import InventarioCore

struct CareLookTests {
    private let today = Day("2026-12-26") ?? .today()

    private func shown(_ day: String) -> String { Day(day)?.shown ?? "" }
    /// Without what decides where a line can break.
    private func plain(_ text: String) -> String { text.replacing("\u{A0}", with: " ") }

    @Test
    func aLateRecordSaysSoInWords() throws {
        let loan = try CareRecord.sample(.loans, ["borrower_name": "Anna", "due_back_at": "2026-12-25"])

        #expect(loan.heading == String(localized: .Care.lentTo("Anna")))
        let detail = try #require(loan.detail(on: today))
        #expect(detail.isLate)
        #expect(plain(detail.text) == plain(String(localized: .Care.trackingOverdueDate(shown("2026-12-25")))))
        #expect(loan.detail(on: today + -1) == CareDetail(text: shown("2026-12-25"), isLate: false))
        #expect(try CareRecord.sample(.loans, ["borrower_name": "Anna"]).detail(on: today) == nil)
    }

    @Test
    func maintenanceSaysHowOftenAndWhetherItIsPaused() throws {
        let row: JSONObject = ["title": "Oil", "next_due_at": "2026-12-01", "interval_days": 90, "enabled": true]
        var paused = row
        paused["enabled"] = false
        let interval = String(localized: .Care.everyDays(90))

        let late = "\(shown("2026-12-01")) · \(interval)"
        #expect(try CareRecord.sample(.maintenance, row).detail(on: today) == CareDetail(text: late, isLate: true))
        let rest = "\(String(localized: .Care.paused)) · \(interval)"
        #expect(try CareRecord.sample(.maintenance, paused).detail(on: today) == CareDetail(text: rest, isLate: false))
    }

    @Test
    func aSupplyShowsItsShop() throws {
        let supply = try CareRecord.sample(.supplies, ["label": "Tubes", "url": "https://shop.example/tubes?size=28"])
        #expect(supply.heading == "Tubes")
        #expect(supply.detail(on: today) == CareDetail(text: "shop.example", isLate: false))
        #expect(try CareRecord.sample(.supplies, ["label": "Tubes", "url": ""]).detail(on: today) == nil)
    }

    // MARK: - The rows of the Activity tab

    private func upcoming(_ kind: String, _ day: String = "2026-12-25") throws -> ActivityLook {
        let entry = try ActivityEntry(upcoming: [
            "kind": .text(kind), "source_id": "1", "title": "Title", "date": .text(day), "commodity_id": "2",
            "commodity": ["id": "2", "name": "Drill"]
        ])
        return ActivityLook(entry, today: today)
    }

    @Test
    func whatComesNextHasNoIntervalThatNobodyKnows() throws {
        let late = CareDetail(text: shown("2026-12-25"), isLate: true).text

        let loan = try upcoming("loan")
        #expect(loan.what == String(localized: .Care.lentTo("Title")))
        #expect(loan.spoken == "Drill, \(loan.what), \(late)")
        #expect(try upcoming("maintenance").spoken == "Drill, Title, \(late)")
        #expect(try upcoming("maintenance", "2026-12-27").detail?.text == shown("2026-12-27"))
        let reminder = String(localized: .Care.reminder)
        #expect(try upcoming("reminder").spoken == "Drill, \(reminder), Title, \(late)")
        let warranty = String(localized: .Care.warranty)
        #expect(try upcoming("warranty").spoken == "Drill, \(warranty), \(shown("2026-12-25"))")
        #expect(try upcoming("birthday").spoken == "Drill, Title, \(shown("2026-12-25"))")
    }

    @Test
    func whatHasEndedShowsTheDayOfItsEnd() throws {
        let entry = try ActivityEntry(.loans, [
            "id": "l1", "borrower_name": "Anna", "due_back_at": "2026-12-01", "returned_at": "2026-12-20",
            "commodity": ["id": "2", "name": "Drill"]
        ])
        #expect(ActivityLook(entry, today: today).detail == CareDetail(text: shown("2026-12-20"), isLate: false))
    }

    @Test
    func eachFilterHasAName() {
        for part in Activity.allCases {
            let names = part.filters.map { String(localized: part.label(of: $0)) }
            #expect(Set(names).count == part.filters.count, "\(part)")
        }
        #expect(String(localized: Activity.upcoming.label(of: "60")).contains("60"))
    }
}
