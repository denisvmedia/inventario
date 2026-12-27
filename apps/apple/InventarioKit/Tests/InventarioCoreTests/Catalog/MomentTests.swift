import Foundation
import Testing

@testable import InventarioCore

struct MomentTests {
    /// The server writes as many digits of a second as the moment has. Nobody reads them.
    @Test(arguments: [
        "2026-12-24T10:15:00Z", "2026-12-24T10:15:00.5Z", "2026-12-24T10:15:00.123Z", "2026-12-24T10:15:00.123456Z",
        "2026-12-24T10:15:00.123456789Z", "2026-12-24T12:15:00+02:00", "2026-12-24T12:15:00.5+02:00"
    ])
    func aMomentHasAnyNumberOfDigits(text: String) {
        #expect(JSONValue.text(text).moment == Date(timeIntervalSince1970: 1_798_107_300))
    }

    @Test(arguments: [JSONValue.null, "", "yesterday", "2026-12-24", 5])
    func anythingElseIsNone(value: JSONValue) {
        #expect(value.moment == nil)
    }
}
