import Foundation

extension Date {
    /// A moment as the server writes it: `2026-12-22T23:30:00.157106Z`, or with a time zone instead of the Z. Nil for
    /// another text.
    init?(moment text: String) {
        // The number of digits after the second differs, and nobody reads them.
        let whole = text.replacing(/\.\d+/, with: "")
        guard let moment = try? Date(whole, strategy: .iso8601) else { return nil }
        self = moment
    }
}

extension JSONValue {
    /// A point in time.
    package var moment: Date? { Date(moment: text) }
}

extension Day {
    /// The day that a person sees for a value of the server: a date as it is, and a moment as the day it falls on in
    /// `zone`. A date can come with midnight, which is no moment.
    public init?(_ value: String, in zone: TimeZone) {
        if let date = Day(String(value.prefix(10))), value.count == 10 || value.dropFirst(10).hasPrefix("T00:00:00") {
            self = date
        } else if let moment = Date(moment: value) {
            self = .today(moment, in: zone)
        } else {
            return nil
        }
    }

    /// The day where the person is.
    public static func today(_ now: Date = .now, in zone: TimeZone) -> Day {
        today(now.addingTimeInterval(TimeInterval(zone.secondsFromGMT(for: now))))
    }

    /// The first moment of the day in UTC. Whoever formats it does that in UTC, too.
    public var start: Date { Date(timeIntervalSince1970: TimeInterval(number) * 86_400) }

    /// The day of a moment of the UTC calendar, such as `start` or the choice in a date field that counts in UTC.
    public init(utc moment: Date) {
        self = .today(moment)
    }

    /// The day as the server writes it.
    public var text: String { start.formatted(.iso8601.year().month().day()) }
}
