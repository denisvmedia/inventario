import Testing

@testable import InventarioApp

struct PinEntryTests {
    /// The PINs that were entered.
    private final class Entered {
        var pins: [String] = []
    }

    private let entered = Entered()

    private func entry(length: Int?, accepts right: String = "2580") -> PinEntry {
        PinEntry(length: length) { [entered] pin in
            entered.pins.append(pin)
            return pin == right
        }
    }

    private func type(_ digits: String, into entry: PinEntry) { digits.forEach(entry.type) }

    @Test
    func theLastDigitChecksThePin() {
        let entry = entry(length: 4)
        type("258", into: entry)
        #expect(entered.pins.isEmpty)
        #expect(entry.filled == 3)
        type("0", into: entry)
        #expect(entered.pins == ["2580"])
        #expect(entry.digits.isEmpty && entry.refusals == 0 && !entry.isRefused)
    }

    @Test
    func theNextPinCanBeginWhileTheDotsShake() {
        let entry = entry(length: 4)
        type("1379", into: entry)
        #expect(entry.refusals == 1 && entry.isRefused)
        #expect(entry.filled == 4)
        type("2", into: entry)
        #expect(!entry.isRefused && entry.filled == 1)
        type("580", into: entry)
        #expect(entered.pins == ["1379", "2580"])
    }

    @Test
    func aNewPinIsConfirmed() {
        let entry = entry(length: nil, accepts: "13579024")
        type("135", into: entry)
        entry.submit()
        #expect(entered.pins.isEmpty && !entry.canSubmit)
        type("7", into: entry)
        #expect(entry.canSubmit && entered.pins.isEmpty)
        type("90246", into: entry)
        #expect(entry.digits == "13579024", "Eight digits are the most")
        entry.submit()
        #expect(entered.pins == ["13579024"])
    }

    @Test
    func deletesTheLastDigit() {
        let entry = entry(length: 4)
        entry.erase()
        #expect(entry.presses == 0)
        type("25", into: entry)
        entry.erase()
        type("380", into: entry)
        #expect(entered.pins == ["2380"])
        type("25", into: entry)
        entry.clear()
        #expect(entry.digits.isEmpty)
    }
}
