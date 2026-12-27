import Foundation

extension JSONValue {
    /// A point in time, such as `2026-12-24T10:15:00.123456Z`. The server leaves the fraction out when it is zero.
    var moment: Date? {
        let formats = [true, false].map { Date.ISO8601FormatStyle(includingFractionalSeconds: $0) }
        return formats.lazy.compactMap { try? $0.parse(self.text) }.first
    }
}
