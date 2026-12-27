import Foundation
import Synchronization

/// The loans, repairs, reminders, maintenance and supplies of the items of `StubItems`. They change as they do on a
/// server, and their days count from today, so that some of them are late.
final class StubCare: Sendable {
    private struct Record: Sendable {
        let id: Int
        /// The last part of the path of the kind.
        let kind: String
        let item: String
        var fields: [String: String]
        var numbers: [String: Int] = [:]
        var isOn = true

        var isOpen: Bool { fields["returned_at"] == nil }
        var due: String { fields["due_back_at"] ?? fields["expected_return_at"] ?? fields["next_due_at"] ?? "" }
        var isAway: Bool { isOpen && ["loans", "services"].contains(kind) }

        var json: [String: Any] {
            var json: [String: Any] = ["id": "\(kind)-\(id)", "commodity_id": item]
            fields.forEach { json[$0] = $1 }
            numbers.forEach { json[$0] = $1 }
            if kind == "maintenance" { json["enabled"] = isOn }
            return json
        }
    }

    private let records = Mutex<[Record]>(StubCare.first)

    /// Nil for a request about something else. `path` is the part after the inventory.
    func answer(
        _ method: String, _ path: String, _ query: [URLQueryItem], _ body: [String: Any]
    ) -> Reply? {
        let parts = path.split(separator: "/").map(String.init)
        let attributes = (body["data"] as? [String: Any])?["attributes"] as? [String: Any] ?? [:]
        if parts.first == "commodities", parts.count > 2, Self.kinds.contains(parts[2]) {
            if parts.count == 3, method == "GET" { return list(ofItem: parts[1], parts[2]) }
            if parts.count == 3 { return add(parts[2], to: parts[1], attributes) }
            return change(method, parts[3], parts.last ?? "", attributes)
        }
        if parts == ["upcoming"] { return upcoming(query) }
        guard let kind = parts.first, Self.kinds.contains(kind), parts.last != "counts" else { return nil }
        return parts.count == 1 ? list(kind, query) : change(method, parts[1], parts.last ?? "", attributes)
    }

    private static let kinds = ["loans", "services", "reminders", "maintenance", "supplies"]

    // MARK: - Reading

    private func list(ofItem item: String, _ kind: String) -> Reply {
        let found = records.withLock { $0.filter { $0.item == item && $0.kind == kind }.map(\.json) }
        return Self.reply(200, found, total: found.count)
    }

    private func list(_ kind: String, _ query: [URLQueryItem]) -> Reply {
        func value(_ name: String) -> String? { query.first { $0.name == name }?.value }
        let state = value("state")
        let found = records.withLock { records in
            records.filter { record in
                guard record.kind == kind else { return false }
                return switch state {
                case "open": record.isOpen
                case "overdue": record.isOpen && !record.due.isEmpty && record.due < Self.day(0)
                case "returned", "completed": !record.isOpen
                default: true
                }
            }
        }
        let (page, size) = (value("page").flatMap(Int.init) ?? 1, value("per_page").flatMap(Int.init) ?? 30)
        let rows = found.dropFirst((page - 1) * size).prefix(size).map { record in
            record.json.merging(["commodity": Self.subject(record.item)]) { $1 }
        }
        return Self.reply(200, Array(rows), total: found.count)
    }

    private func upcoming(_ query: [URLQueryItem]) -> Reply {
        let end = Self.day(query.first { $0.name == "days" }?.value.flatMap(Int.init) ?? 30)
        let names = ["loans": "loan", "maintenance": "maintenance", "reminders": "reminder"]
        let rows = records.withLock { records in
            records.compactMap { record -> [String: Any]? in
                let day = record.fields["due_on"] ?? record.due
                guard let kind = names[record.kind], record.isOpen, record.isOn, !day.isEmpty, day <= end else {
                    return nil
                }
                return [
                    "kind": kind, "source_id": "\(record.kind)-\(record.id)", "date": day,
                    "title": record.fields["title"] ?? record.fields["borrower_name"] ?? "",
                    "commodity_id": record.item, "commodity": Self.subject(record.item)
                ]
            }
        }
        let sorted = rows.sorted { ($0["date"] as? String ?? "") < ($1["date"] as? String ?? "") }
        return Self.reply(200, sorted, total: sorted.count)
    }

    // MARK: - Writing

    private func add(_ kind: String, to item: String, _ attributes: [String: Any]) -> Reply {
        records.withLock { records in
            let isAway = records.contains { $0.item == item && $0.isAway }
            if isAway, ["loans", "services"].contains(kind) { return .status(409) }
            var record = Record(id: records.count + 100, kind: kind, item: item, fields: [:])
            Self.fill(&record, attributes)
            records.append(record)
            return Self.reply(201, record.json)
        }
    }

    private func change(
        _ method: String, _ id: String, _ last: String, _ attributes: [String: Any]
    ) -> Reply {
        records.withLock { records in
            guard let index = records.firstIndex(where: { "\($0.kind)-\($0.id)" == id }) else { return .status(404) }
            switch (method, last) {
            case ("DELETE", _):
                records.remove(at: index)
                return .status(204)
            case ("POST", "return"):
                guard records[index].isOpen else { return .status(409) }
                Self.fill(&records[index], attributes)
            case ("POST", "done"):
                let interval = records[index].numbers["interval_days"] ?? 1
                records[index].fields["next_due_at"] = Self.day(interval, after: attributes["done_at"] as? String)
            default: Self.fill(&records[index], attributes)
            }
            return Self.reply(200, records[index].json)
        }
    }

    private static func fill(_ record: inout Record, _ attributes: [String: Any]) {
        for (name, value) in attributes {
            if name == "enabled" {
                record.isOn = value as? Bool ?? true
            } else if let text = value as? String {
                record.fields[name] = text
            } else if let number = value as? Int {
                record.numbers[name] = number
            } else if value is NSNull {
                record.fields[name] = nil
            }
        }
    }

    // MARK: - The first records

    private static let first: [Record] = [
        Record(id: 1, kind: "loans", item: "9", fields: [
            "borrower_name": "Kateřina", "lent_at": day(-3), "due_back_at": day(10),
            "borrower_contact": "katerina@example.org"
        ]),
        Record(id: 2, kind: "loans", item: "6", fields: [
            "borrower_name": "A neighbor", "lent_at": day(-40), "due_back_at": day(-5)
        ]),
        Record(id: 3, kind: "loans", item: "12", fields: [
            "borrower_name": "Boris", "lent_at": day(-90), "due_back_at": day(-60), "returned_at": day(-62)
        ]),
        Record(id: 4, kind: "services", item: "2", fields: [
            "provider_name": "Northwind workshop", "sent_at": day(-12), "expected_return_at": day(4),
            "reason": "The rear brake squeaks."
        ]),
        Record(
            id: 5, kind: "reminders", item: "10",
            fields: ["title": "Renew the insurance", "due_on": day(12), "repeat_unit": "year"],
            numbers: ["repeat_interval": 1]
        ),
        Record(
            id: 6, kind: "reminders", item: "2",
            fields: ["title": "Pump up the tires", "due_on": day(2), "repeat_unit": "week"],
            numbers: ["repeat_interval": 2]
        ),
        Record(
            id: 7, kind: "maintenance", item: "7", fields: ["title": "Clean the coils", "next_due_at": day(-2)],
            numbers: ["interval_days": 180]
        ),
        Record(
            id: 8, kind: "maintenance", item: "2", fields: ["title": "Oil the chain", "next_due_at": day(20)],
            numbers: ["interval_days": 90]
        ),
        Record(
            id: 9, kind: "maintenance", item: "2", fields: ["title": "Wax the frame", "next_due_at": day(-30)],
            numbers: ["interval_days": 365], isOn: false
        ),
        Record(id: 10, kind: "supplies", item: "2", fields: [
            "label": "Inner tubes, 28 inches", "url": "https://shop.example/inner-tubes"
        ])
    ]

    /// The day that is `number` days after `start`, or after today.
    static func day(_ number: Int, after start: String? = nil) -> String {
        let style = Date.ISO8601FormatStyle().year().month().day()
        let first = start.flatMap { try? style.parse($0) } ?? .now
        return first.addingTimeInterval(TimeInterval(number) * 86_400).formatted(style)
    }

    private static func subject(_ id: String) -> [String: Any] {
        guard let item = StubItems.all.first(where: { String($0.id) == id }) else { return ["id": id] }
        let cover: [String: Any] = [
            "file_id": id, "thumbnails": ["medium": "/api/v1/files/download/thumbnails/\(id)/medium"]
        ]
        let subject: [String: Any] = ["id": id, "name": item.name, "type": item.type]
        return item.hasCover ? subject.merging(["cover": cover]) { $1 } : subject
    }

    private static func reply(_ status: Int, _ data: Any, total: Int = 1) -> Reply {
        let json = try? JSONSerialization.data(withJSONObject: ["data": data, "meta": ["total": total]])
        return .status(status, String(bytes: json ?? Data(), encoding: .utf8) ?? "{}")
    }
}
