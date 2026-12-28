import InventarioCore
import Observation

/// What the shell asks the server for.
protocol InventoryService: Sendable {
    func inventories() async throws -> [Inventory]
    func defaultInventory() async throws -> Inventory.ID?
    func create(_ inventory: NewInventory) async throws -> Inventory
    func invitation(_ token: String) async throws -> Invitation
    func accept(invitation token: String) async throws -> Inventory.ID

    func locations(of inventory: Inventory) async throws -> [Location]
    func areas(of inventory: Inventory) async throws -> [Area]
    func itemTypes(of inventory: Inventory) async throws -> [ItemType]
    func tags(of inventory: Inventory) async throws -> [ItemTag]
    func sellers(of inventory: Inventory) async throws -> [Seller]
    func customFields(of inventory: Inventory) async throws -> [CustomField]
    func savedViews(of inventory: Inventory) async throws -> [SavedView]
    func inboxCount(of inventory: Inventory) async throws -> Int
}

extension Connection: InventoryService {}

/// The open inventory. Every screen gets it: it has the inventory, the way to the server, and the lists that several
/// screens need.
@Observable
final class Workspace {
    /// The present state of the inventory. Its id never changes in a workspace.
    private(set) var inventory: Inventory
    /// The account, its server and whether somebody else uses it.
    let active: Connections.Active
    /// Whose files the features keep in `AccountFolders.ofThisApp`.
    let owner: DataOwner
    /// The pictures and files of the inventory. All inventories of the account share one folder.
    let files: FileCache
    /// What the screens around an item tell each other.
    let items = ItemMemory()
    /// What the screens of the places tell each other.
    let places = PlaceMemory()

    /// Goes up when what the server has may have changed: after a save, a finished upload, a pull and the return of the
    /// network. A screen loads with `.task(id: workspace.version)`.
    private(set) var version = 0
    /// Whether the account can write in another inventory, too, so that an item can move there.
    private(set) var canMoveItems: Bool

    private(set) var locations: [Location] = []
    private(set) var areas: [Area] = []
    /// Whether `locations` and `areas` are what the server has said at least once.
    private(set) var hasLoadedPlaces = false
    /// Why there are no locations and areas. The other lists have no failure: a screen without them has less to offer.
    private(set) var placesFailure: Failure?
    /// The version that the last load of the places was for, once it has ended.
    private(set) var placesVersion = -1
    private(set) var itemTypes: [ItemType] = []
    private(set) var tags: [ItemTag] = []
    private(set) var sellers: [Seller] = []
    private(set) var savedViews: [SavedView] = []
    private(set) var customFields: [CustomField] = []
    /// Whether `customFields` is what the server has said at least once. The form of an item must know, or it would
    /// delete the values of fields that it does not know.
    private(set) var hasLoadedCustomFields = false
    /// Why `customFields` may be old or missing.
    private(set) var customFieldsFailure: Failure?
    private(set) var inboxCount = 0

    /// Whether something could not be loaded because the server was out of reach.
    @ObservationIgnored private(set) var isWaitingForNetwork = false
    @ObservationIgnored private let service: any InventoryService

    /// The way to the server for the calls of a feature.
    var connection: Connection { active.connection }

    var canWrite: Bool { inventory.canWrite }
    var canManagePlaces: Bool { inventory.canManagePlaces }
    /// With one location, no screen offers a choice between locations or names the location of an area.
    var hasSeveralLocations: Bool { locations.count > 1 }

    init(
        _ inventory: Inventory, among inventories: [Inventory], active: Connections.Active, owner: DataOwner,
        service: any InventoryService
    ) {
        self.inventory = inventory
        self.active = active
        self.owner = owner
        files = FileCache(
            in: AccountFolders.ofThisApp.location("files", of: owner, in: .cache), for: inventory.slug,
            from: active.connection
        )
        self.service = service
        canMoveItems = Self.canMoveItems(from: inventory, among: inventories)
    }

    private static func canMoveItems(from inventory: Inventory, among inventories: [Inventory]) -> Bool {
        inventories.contains { $0.id != inventory.id && $0.canWrite }
    }

    /// Takes over what the list of the inventories says now, such as another role.
    func update(_ inventory: Inventory, among inventories: [Inventory]) {
        if inventory != self.inventory { self.inventory = inventory }
        canMoveItems = Self.canMoveItems(from: inventory, among: inventories)
    }

    /// The name of an area, with its location when there are several.
    func name(ofArea id: Area.ID) -> String? {
        guard let area = areas.first(where: { $0.id == id }) else { return nil }
        guard hasSeveralLocations, let location = locations.first(where: { $0.id == area.location }) else {
            return area.name
        }
        return "\(location.name), \(area.name)"
    }

    // MARK: - Loading

    /// Tells every screen to load again.
    func reload() {
        isWaitingForNetwork = false
        version += 1
    }

    /// A screen could not load. It loads again when the server may be in reach.
    func missed(_ failure: Failure) {
        if failure == .network { isWaitingForNetwork = true }
    }

    /// The Inbox has found out how many entries wait there. The badge of its tab has the same number.
    func inboxHas(_ count: Int) {
        if count != inboxCount { inboxCount = count }
    }

    /// The network is back, or the app is.
    func serverMayBeInReach() {
        if isWaitingForNetwork { reload() }
    }

    /// Loads the shared lists. A list that cannot be loaded stays as it was.
    func loadLists() async {
        async let places: Void = loadPlaces()
        async let fields: Void = loadCustomFields()
        async let itemTypes = load { try await $0.itemTypes(of: $1) }
        async let tags = load { try await $0.tags(of: $1) }
        async let sellers = load { try await $0.sellers(of: $1) }
        async let views = load { try await $0.savedViews(of: $1) }
        async let inbox = load { try await $0.inboxCount(of: $1) }
        self.itemTypes = await itemTypes ?? self.itemTypes
        self.tags = await tags ?? self.tags
        self.sellers = await sellers ?? self.sellers
        savedViews = await views ?? savedViews
        inboxCount = await inbox ?? inboxCount
        _ = await (places, fields)
    }

    private func loadPlaces() async {
        let (service, inventory, version) = (service, inventory, version)
        async let locations = service.locations(of: inventory)
        async let areas = service.areas(of: inventory)
        do {
            (self.locations, self.areas) = try await (locations, areas)
            hasLoadedPlaces = true
            placesFailure = nil
        } catch {
            guard let failure = note(error) else { return }
            placesFailure = failure
        }
        placesVersion = version
    }

    private func loadCustomFields() async {
        do {
            customFields = try await service.customFields(of: inventory)
            hasLoadedCustomFields = true
            customFieldsFailure = nil
        } catch {
            customFieldsFailure = note(error) ?? customFieldsFailure
        }
    }

    private func load<Value: Sendable>(
        _ request: @Sendable (any InventoryService, Inventory) async throws -> Value
    ) async -> Value? {
        do {
            return try await request(service, inventory)
        } catch {
            _ = note(error)
            return nil
        }
    }

    /// Nil for a request that was canceled, for example because the next one has begun. It says nothing about the
    /// server, so an earlier failure stays.
    private func note(_ error: any Error) -> Failure? {
        guard let failure = error as? Failure else { return nil }
        missed(failure)
        return failure
    }
}
