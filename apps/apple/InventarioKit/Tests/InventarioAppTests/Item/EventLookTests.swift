import Foundation
import Testing
import UIKit

@testable import InventarioApp
@testable import InventarioCore

struct EventLookTests {
    private func event(
        _ kind: String, _ before: JSONValue = .null, _ after: JSONValue = .null, note: String = ""
    ) throws -> ItemEvent {
        try ItemEvent([
            "id": "1", "kind": .text(kind), "before": before, "after": after, "note": .text(note),
            "occurred_at": "2026-12-22T10:00:00Z", "meta": ["actor": ["name": "Made-up Person"]]
        ])
    }

    @Test
    func eachKindHasALabelOfItsOwn() throws {
        let kinds = ItemEvent.Kind.allCases
        let labels = try kinds.map { try event($0.rawValue).label.key }
        #expect(Set(labels).count == kinds.count)
        for kind in kinds { #expect(UIImage(systemName: try event(kind.rawValue).symbol) != nil, "\(kind)") }
    }

    @Test
    func aKindThatIsNewShowsAsAChangeOfTheDetails() throws {
        let event = try event("painted", note: "Blue")
        #expect(event.label.key == "event_updated")
        #expect(event.line.hasSuffix("Made-up Person"))
    }

    @Test
    func theDetailTellsBothSides() async throws {
        let service = StubInventories()
        service.change {
            $0.areas = .success([Area(id: "a1", location: "l1", name: "Kitchen", icon: "")])
        }
        let workspace = try await Workspace.sample(service)
        await workspace.loadLists()
        func detail(_ kind: String, _ before: JSONValue, _ after: JSONValue, note: String = "") throws -> String {
            try event(kind, before, after, note: note).detail(in: workspace)
        }

        #expect(try detail("status_changed", ["status": "in_use"], ["status": "sold"]) == "In use → Sold")
        #expect(try detail("moved", ["area_id": ""], ["area_id": "a1"]) == "Unassigned → Kitchen")
        #expect(
            try detail("price_changed", ["current_price": "10"], ["current_price": "12.50"])
                == "\(Decimal(10).money(in: "EUR")) → \(Decimal(12.5).money(in: "EUR"))"
        )
        #expect(
            try detail("price_changed", ["current_price": .null], ["current_price": "12"])
                == Decimal(12).money(in: "EUR")
        )
        #expect(try detail("lent_out", .null, ["borrower_name": "A neighbor"]) == "A neighbor")
        #expect(try detail("back_from_service", ["provider_name": "A shop"], .null) == "A shop")
        #expect(try detail("updated", ["name": "a"], ["name": "b"], note: "Renamed") == "Renamed")
    }
}
