import Foundation

/// A day without a time, as the server writes it: `2026-12-25`.
public struct Day: Hashable, Comparable, Sendable {
    /// Days since the first one of 1970.
    let number: Int

    /// Nil for a text that is no day, such as the 30th of February.
    public init?(_ text: String) {
        let parts = text.split(separator: "-", omittingEmptySubsequences: false)
        guard parts.map(\.utf8.count) == [4, 2, 2], parts.allSatisfy({ $0.utf8.allSatisfy(Self.digits.contains) }),
            let year = Int(parts[0]), let month = Int(parts[1]), let day = Int(parts[2]), (1...12).contains(month),
            day > 0, day <= Self.length(of: month, in: year)
        else { return nil }
        // The year starts in March here, so that the leap day is its last one.
        let shifted = month > 2 ? year : year - 1
        let days = (153 * (month > 2 ? month - 3 : month + 9) + 2) / 5 + day - 1
        number = 365 * shifted + shifted / 4 - shifted / 100 + shifted / 400 + days - 719_468
    }

    private init(number: Int) {
        self.number = number
    }

    /// The day on the server, which counts in UTC.
    public static func today(_ now: Date = .now) -> Day {
        Day(number: Int((now.timeIntervalSince1970 / 86_400).rounded(.down)))
    }

    public static func < (left: Day, right: Day) -> Bool { left.number < right.number }
    public static func + (day: Day, days: Int) -> Day { Day(number: day.number + days) }

    private static let digits = UInt8(ascii: "0")...UInt8(ascii: "9")

    private static func length(of month: Int, in year: Int) -> Int {
        let isLeap = year.isMultiple(of: 4) && (!year.isMultiple(of: 100) || year.isMultiple(of: 400))
        return month == 2 ? (isLeap ? 29 : 28) : [4, 6, 9, 11].contains(month) ? 30 : 31
    }
}

extension WarrantyState {
    /// How many days before its end a warranty begins to expire.
    static let notice = 60

    /// The warranty of an item that ends on `expiry`. The server knows none for a draft and for an item that is not in
    /// use.
    public init?(expiry: Day?, status: ItemStatus?, isDraft: Bool, today: Day = .today()) {
        guard let expiry, status == .inUse, !isDraft else { return nil }
        self = expiry < today ? .expired : expiry <= today + Self.notice ? .expiring : .active
    }
}
