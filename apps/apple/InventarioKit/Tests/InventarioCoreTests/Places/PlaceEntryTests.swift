import Testing

@testable import InventarioCore

struct PlaceEntryTests {
    @Test
    func theLimitsAreThoseOfTheOtherApps() {
        let long = String(repeating: "é", count: 2100)
        var (location, area) = (LocationEntry(), AreaEntry())
        (location.name, location.description, location.address, area.name) = (long, long, long, long)

        #expect(location.name.count == 200)
        #expect(location.description.count == 200)
        #expect(location.address.count == 2000)
        #expect(area.name.count == 200)
    }

    @Test
    func aDescriptionIsOneLineAndAnAddressIsNot() {
        var entry = LocationEntry()
        entry.description = "One\nTwo\r\nThree"
        entry.address = "One\nTwo"

        #expect(entry.description == "One Two Three")
        #expect(entry.address == "One\nTwo")
    }

    @Test
    func aPlaceNeedsANameAndAnAreaALocation() {
        var (location, area) = (LocationEntry(), AreaEntry())
        #expect(!location.isComplete)
        location.name = "  \n"
        #expect(!location.isComplete)
        location.name = "House"
        #expect(location.isComplete)

        area.name = "Kitchen"
        #expect(!area.isComplete)
        area.location = "l1"
        #expect(area.isComplete)
        area.name = " "
        #expect(!area.isComplete)
    }

    /// The numbers and the order of the Android app.
    @Test
    func thePicturesToChooseFromAreDifferent() {
        #expect(Set(LocationEntry.icons).count == 12 && LocationEntry.icons.count == 12)
        #expect(Set(AreaEntry.icons).count == 20 && AreaEntry.icons.count == 20)
    }
}
