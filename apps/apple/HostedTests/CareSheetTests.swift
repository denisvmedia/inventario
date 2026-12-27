import SwiftUI
import Testing
import UIKit

@testable import InventarioApp
@testable import InventarioCore

/// Runs inside the app, because only a window has text fields.
@MainActor
struct CareSheetTests {
    private let today = Day("2026-12-26") ?? .today()

    private func fields(_ kind: CareKind, _ row: JSONObject) async throws -> [String] {
        var row = row
        row["id"] = "r1"
        let record = try CareRecord(kind, .object(row))
        // The rows that are out of sight have no fields, so the window is as high as the form.
        let sheet = CareSheet(record, currency: "EUR", today: today) { _ in } delete: {}
        let window = try HostedWindow(sheet)
        defer { window.close() }
        window.window.frame.size.height = 2400
        try await wait { !window.inputs.isEmpty }
        try await Task.sleep(for: .milliseconds(500))
        return window.inputs.map(\.entered)
    }

    @Test(.timeLimit(.minutes(5)))
    func eachFormHasWhatTheRecordSays() async throws {
        #expect(
            try await fields(.loans, [
                "borrower_name": "Anna", "borrower_contact": "anna@example.org", "borrower_note": "Until spring"
            ]) == ["Anna", "anna@example.org", "Until spring"]
        )
        #expect(
            try await fields(.supplies, ["label": "Tubes", "url": "https://shop.example", "notes": "Two"])
                == ["Tubes", "https://shop.example", "Two"]
        )
        #expect(
            try await fields(.maintenance, ["title": "Oil", "interval_days": 90, "notes": "Thin"])
                == ["Oil", "90", "Thin"]
        )
        #expect(
            try await fields(.reminders, [
                "title": "Renew", "due_on": "2027-01-01", "repeat_unit": "year", "repeat_interval": 2
            ]) == ["Renew", "2"]
        )
        #expect(try await fields(.reminders, ["title": "Renew", "due_on": "2027-01-01"]) == ["Renew"])
    }

    /// The currency matters only with a cost. The first one is that of the inventory.
    @Test(.timeLimit(.minutes(5)))
    func aRepairWithACostHasACurrency() async throws {
        #expect(
            try await fields(.services, ["provider_name": "Workshop", "reason": "Brake"])
                == ["Workshop", "", "Brake", ""]
        )
        #expect(
            try await fields(.services, [
                "provider_name": "Workshop", "cost_amount": "120", "cost_currency": "CZK"
            ]) == ["Workshop", "", "", "120", "CZK"]
        )
    }
}
