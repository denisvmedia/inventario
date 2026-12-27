import Testing

@testable import InventarioApp
@testable import InventarioCore

@Suite(.timeLimit(.minutes(5)))
struct PlaceEditorTests {
    private let service = StubPlaces()
    private let house = Location.sample("house", "House", icon: "🦄", description: "Old", address: "One\nTwo")
    private let cabin = Location.sample("cabin", "Cabin")
    private let kitchen = Area.sample("kitchen", in: "house", "Kitchen")
    private let attic = Area.sample("attic", in: "cabin", "Attic")

    private func save(_ editor: PlaceEditor) async throws -> PlaceEditor.End? {
        var end: PlaceEditor.End?
        editor.save { end = $0 }
        try await wait { !editor.submission.isBusy }
        return end
    }

    private func delete(_ editor: PlaceEditor) async throws -> PlaceEditor.End? {
        var end: PlaceEditor.End?
        editor.delete { end = $0 }
        try await wait { !editor.submission.isBusy }
        return end
    }

    @Test
    func aChangeSendsEverythingThatTheLocationHas() async throws {
        let workspace = try await Workspace.with([house])
        let editor = PlaceEditor(.place(.location, "house"), in: workspace, service: service)
        #expect(!editor.isEdited)
        editor.name = "Villa"
        #expect(editor.isEdited)

        #expect(try await save(editor) == .saved)

        var expected = LocationEntry(house)
        expected.name = "Villa"
        #expect(service.now.changes == [.location(expected, id: "house")])
        #expect(expected.address == "One\nTwo" && expected.icon == "🦄" && expected.description == "Old")
        #expect(workspace.version == 1)
    }

    @Test
    func aNewAreaBelongsToTheLocationItWasStartedFrom() async throws {
        let workspace = try await Workspace.with([house])
        let editor = PlaceEditor(.newArea(location: "house"), in: workspace, service: service)
        #expect(!editor.isComplete)
        #expect(!editor.hasLocations)
        editor.name = "Hall"
        editor.icon = "📚"

        #expect(try await save(editor) == .saved)

        var expected = AreaEntry(in: "house")
        (expected.name, expected.icon) = ("Hall", "📚")
        #expect(service.now.changes == [.area(expected, id: nil)])
    }

    @Test
    func withSeveralLocationsThePersonChoosesOne() async throws {
        let workspace = try await Workspace.with([house, cabin])
        let editor = PlaceEditor(.newArea(location: ""), in: workspace, service: service)
        editor.name = "Hall"
        #expect(editor.hasLocations)
        #expect(!editor.isComplete)
        #expect(try await save(editor) == nil)

        editor.area.location = "cabin"
        #expect(editor.isComplete)
        #expect(!PlaceEditor(.newLocation, in: workspace, service: service).hasLocations)
    }

    @Test
    func aPictureOfAnotherAppComesFirst() async throws {
        let workspace = try await Workspace.with([house, cabin], [kitchen])
        func icons(_ edit: PlaceEdit) -> [String] { PlaceEditor(edit, in: workspace, service: service).icons }

        #expect(icons(.place(.location, "house")) == ["🦄"] + LocationEntry.icons)
        #expect(icons(.place(.location, "cabin")) == LocationEntry.icons)
        #expect(icons(.place(.area, "kitchen")) == AreaEntry.icons)
        #expect(icons(.newLocation) == LocationEntry.icons)
    }

    @Test
    func aRefusedChangeStaysInTheForm() async throws {
        let workspace = try await Workspace.with([house])
        let editor = PlaceEditor(.place(.location, "house"), in: workspace, service: service)
        editor.name = "Villa"
        service.change { $0.failure = .forbidden }

        #expect(try await save(editor) == nil)

        #expect(editor.submission.failure == .forbidden)
        #expect(editor.name == "Villa")
        #expect(workspace.version == 0)
    }

    // MARK: - Deletion

    @Test
    func aDeletedLocationTakesItsAreasAlong() async throws {
        let workspace = try await Workspace.with([house, cabin], [kitchen, attic])
        let editor = PlaceEditor(.place(.location, "house"), in: workspace, service: service)

        #expect(try await delete(editor) == .deleted)

        #expect(service.now.changes == [.deleted(.location, "house")])
        #expect(workspace.places.deleted == ["house", "kitchen"])
        #expect(workspace.version == 1)
    }

    @Test
    func aDeletionThatFailsLeavesThePlace() async throws {
        let workspace = try await Workspace.with([house], [kitchen])
        let editor = PlaceEditor(.place(.area, "kitchen"), in: workspace, service: service)
        service.change { $0.failure = .network }

        #expect(try await delete(editor) == nil)

        #expect(editor.submission.failure == .network)
        #expect(workspace.places.deleted.isEmpty)
        #expect(workspace.version == 0)
    }

    /// The server finds nothing in an area that is gone, and the person would see an empty list without knowing why.
    @Test
    func aListDropsTheFilterForADeletedPlace() {
        func list(_ change: (inout CatalogQuery) -> Void) -> ItemList {
            var query = CatalogQuery()
            change(&query)
            return ItemList(query, in: .sample("home"), service: StubItems())
        }
        let filtered = list {
            $0.area = "kitchen"
            $0.isLent = true
        }
        filtered.leave(["house", "kitchen"])
        #expect(filtered.query == CatalogQuery { $0.isLent = true })

        let other = list {
            $0.area = "attic"
            $0.isLent = true
        }
        other.leave(["house", "kitchen"])
        #expect(other.query.area == "attic")

        // It is about this area and nothing else.
        let subject = list { $0.area = "kitchen" }
        subject.leave(["kitchen"])
        #expect(subject.query.area == "kitchen")
    }
}
