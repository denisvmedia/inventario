import InventarioCore
import Observation

/// The inventories of a signed-in person, and which one is open.
@Observable
final class Home {
    enum Stage {
        case loading
        case failed(Failure)
        /// No inventory is open. The person opens, creates or joins one.
        case choosing
        case open(Workspace, Navigator)
    }

    private(set) var stage = Stage.loading
    private(set) var inventories: [Inventory] = []
    /// Why the list could not be loaded, also while an inventory from the memory of the device is open.
    private(set) var failure: Failure?
    /// Whether the sheet with the inventories is open.
    var isChoosing = false

    let active: Connections.Active
    private(set) var account: Account
    let service: any InventoryService
    @ObservationIgnored private let owner: DataOwner
    @ObservationIgnored private let remembered: LocalCopy<RememberedInventories>
    @ObservationIgnored private let place: LocalCopy<Navigator.Place>
    /// The one that was open last on this device.
    @ObservationIgnored private var last: Inventory.ID?
    /// Counts the requests for the list. An answer that a later request has overtaken could lack a new inventory.
    @ObservationIgnored private var request = 0
    /// The one that the person has just created or joined. It opens with the first list that has it.
    @ObservationIgnored private var chosen: Inventory.ID?

    /// Opens the last inventory at once, without the server.
    init(_ active: Connections.Active, account: Account, service: any InventoryService, folders: AccountFolders) {
        self.active = active
        self.account = account
        self.service = service
        owner = DataOwner(scope: active.scope, account: account.id)
        remembered = LocalCopy("inventories", of: owner, in: folders)
        place = LocalCopy("place", of: owner, in: folders)
        guard !active.isBorrowed, let known = remembered.read() else { return }
        inventories = known.inventories
        last = known.last
        if case .open(let inventory) = Opening(inventories, last: last, preferred: .some(nil)) { show(inventory) }
    }

    /// The open inventory, if there is one.
    var workspace: Workspace? { if case .open(let workspace, _) = stage { workspace } else { nil } }

    var navigator: Navigator? { if case .open(_, let navigator) = stage { navigator } else { nil } }
    var hasSeveral: Bool { inventories.count > 1 }

    /// The currency that a new inventory starts with.
    var usualCurrency: String { workspace?.inventory.currency ?? CurrencyCode.usual(in: .current).text }

    // MARK: - Loading

    /// Loads the list, and opens what the person expects when nothing is open. `new` is an inventory that they have
    /// just created or joined.
    func load(opening new: Inventory.ID? = nil) async {
        if let new { chosen = new }
        request += 1
        let number = request
        do {
            let list = try await service.inventories()
            guard number == request else { return }
            failure = nil
            inventories = list
            if let chosen, let inventory = list.first(where: { $0.id == chosen }) {
                show(inventory)
            } else if let workspace {
                if let inventory = list.first(where: { $0.id == workspace.inventory.id }) {
                    workspace.update(inventory, among: list)
                } else {
                    // The person is no longer a member, or the inventory is gone.
                    try await decide()
                }
            } else {
                try await decide()
            }
            remember()
        } catch {
            guard number == request, let failure = error as? Failure else { return }
            self.failure = failure
            workspace?.missed(failure)
            if workspace == nil { stage = .failed(failure) }
        }
    }

    /// Tries again after a failure.
    func retry() async {
        if case .failed = stage { stage = .loading }
        await load()
    }

    /// The network is back, or the app is.
    func serverMayBeInReach() {
        if case .failed(.network) = stage {
            Task { await retry() }
        } else {
            workspace?.serverMayBeInReach()
        }
    }

    /// The person has joined an inventory. It opens when it is the only one. Otherwise the person sees it in the list.
    func joined() async {
        await load()
        if workspace != nil, hasSeveral { isChoosing = true }
    }

    private func decide() async throws {
        var opening = Opening(inventories, last: last, preferred: nil)
        if opening == .askForDefault {
            opening = Opening(inventories, last: last, preferred: .some(try await service.defaultInventory()))
        }
        if case .open(let inventory) = opening { show(inventory) } else { stage = .choosing }
    }

    /// The same person has another name now.
    func rename(_ account: Account) {
        self.account = account
    }

    // MARK: - Opening

    /// Opens another inventory at the same tab.
    func open(_ inventory: Inventory) {
        guard inventory.id != workspace?.inventory.id else { return }
        show(inventory)
        remember()
    }

    private func show(_ inventory: Inventory) {
        let place: Navigator.Place? = if case .open(let workspace, let navigator) = stage {
            navigator.place(in: workspace.inventory.id)
        } else {
            takePlace()
        }
        let workspace = Workspace(inventory, among: inventories, active: active, owner: owner, service: service)
        stage = .open(workspace, Navigator(place, in: inventory.id))
        last = inventory.id
        chosen = nil
    }

    // MARK: - The memory of the device

    /// An operator who acts as the person changes nothing in what the person finds later.
    private func remember() {
        guard !active.isBorrowed else { return }
        remembered.write(RememberedInventories(inventories: inventories, last: last))
    }

    /// Keeps where the person is. The app calls this when it leaves the screen, because the system can end it then.
    func keepPlace() {
        guard !active.isBorrowed, case .open(let workspace, let navigator) = stage else { return }
        place.write(navigator.place(in: workspace.inventory.id))
    }

    /// The place is good for one start. If a page of it ends the app, the next start is at the root of the tabs.
    private func takePlace() -> Navigator.Place? {
        guard !active.isBorrowed else { return nil }
        defer { place.delete() }
        return place.read()
    }
}
