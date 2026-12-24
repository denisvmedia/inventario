import Foundation
import Testing

@testable import InventarioCore

struct MomentTests {
    /// The server writes as many digits of a second as the moment has.
    @Test(arguments: [
        ("2026-12-24T10:15:00Z", 0), ("2026-12-24T10:15:00.5Z", 0.5), ("2026-12-24T10:15:00.123Z", 0.123),
        ("2026-12-24T10:15:00.123456Z", 0.123456), ("2026-12-24T10:15:00.123456789Z", 0.123456789),
        ("2026-12-24T12:15:00+02:00", 0)
    ])
    func aMomentHasAnyNumberOfDigits(text: String, fraction: Double) throws {
        let moment = try #require(JSONValue.text(text).moment)
        #expect(abs(moment.timeIntervalSince1970 - 1_798_107_300 - fraction) < 0.001)
    }

    @Test(arguments: [JSONValue.null, "", "yesterday", "2026-12-24", 5])
    func anythingElseIsNone(value: JSONValue) {
        #expect(value.moment == nil)
    }
}
