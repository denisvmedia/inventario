import InventarioCore
import Observation

/// The inventories of a signed-in person, and which one is open.
@Observable
final class Home {
    enum Stage {
        case loading
        /// No inventory is open. The person opens, creates or joins one, or reads why there is no list.
        case choosing
        case open(Workspace, Navigator)
    }

    /// What the person expects from the next list, after they have created or joined an inventory.
    private enum Wish {
        case open(Inventory.ID)
        /// The list appears when there are several.
        case list
    }

    private(set) var stage = Stage.loading
    private(set) var inventories: [Inventory] = []
    /// Why the list may be old, or why there is none.
    private(set) var failure: Failure?
    /// Whether the person has asked for something that needs a new list.
    private(set) var isWaiting = false
    /// Whether the sheet with the inventories is open.
    var isChoosing = false {
        didSet { showInventories(isChoosing) }
    }
    @ObservationIgnored var showInventories: (Bool) -> Void = { _ in }

    let active: Connections.Active
    private(set) var account: Account
    let service: any InventoryService
    @ObservationIgnored private let owner: DataOwner
    @ObservationIgnored private let remembered: LocalCopy<RememberedInventories>
    @ObservationIgnored private let place: LocalCopy<Navigator.Place>
    /// Nil for an operator who acts as the person.
    @ObservationIgnored private let forms: FormStore?
    /// The one that was open last on this device.
    @ObservationIgnored private var last: Inventory.ID?
    /// Counts the requests for the list. An answer that a later request has overtaken could lack a new inventory.
    @ObservationIgnored private var request = 0
    @ObservationIgnored private var wish: Wish?
    /// What had to wait because of a failure. It comes back when the person tries again.
    @ObservationIgnored private var missedWish: Wish?

    /// Opens the last inventory at once, without the server.
    init(_ active: Connections.Active, account: Account, service: any InventoryService, folders: AccountFolders) {
        self.active = active
        self.account = account
        self.service = service
        owner = DataOwner(scope: active.scope, account: account.id)
        remembered = LocalCopy("inventories", of: owner, in: folders)
        place = LocalCopy("place", of: owner, in: folders)
        forms = active.isBorrowed ? nil : FormStore(folders, of: owner)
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

    /// Loads the list, and opens what the person expects when nothing is open.
    func load() async {
        request += 1
        let number = request
        do {
            let list = try await service.inventories()
            guard number == request else { return }
            failure = nil
            inventories = list
            let wish = wish
            forgetWishes()
            if case .open(let id) = wish, let new = list.first(where: { $0.id == id }) {
                show(new)
            } else if let workspace, let inventory = list.first(where: { $0.id == workspace.inventory.id }) {
                workspace.update(inventory, among: list)
            } else {
                // Also when the person is no longer a member of the open one, or when it is gone.
                try await decide(number)
            }
            if case .list = wish, workspace != nil, hasSeveral { isChoosing = true }
            remember()
        } catch {
            guard number == request, let failure = error as? Failure else { return }
            miss(failure)
        }
    }

    /// The person has created an inventory. It opens with the first list that has it.
    func created(_ inventory: Inventory) async { await wait(for: .open(inventory.id)) }

    /// The person has joined an inventory. It opens when it is the only one. Otherwise the person sees it in the list.
    func joined() async { await wait(for: .list) }

    /// Tries again after a failure.
    func retry() async { await wait(for: wish ?? missedWish) }

    private func wait(for wish: Wish?) async {
        isWaiting = true
        defer { isWaiting = false }
        self.wish = wish
        await load()
    }

    /// The network is back, or the app is.
    func serverMayBeInReach() {
        if let workspace {
            workspace.serverMayBeInReach()
        } else if failure == .network {
            Task { await retry() }
        }
    }

    private func miss(_ failure: Failure) {
        self.failure = failure
        guard let workspace else { return stage = .choosing }
        workspace.missed(failure)
        guard let wish else { return }
        // The creation has worked, so the person must read what has not. The open inventory can have a form that they
        // go on with, so from now on only they decide when another one takes its place.
        isChoosing = true
        missedWish = wish
        self.wish = nil
    }

    private func forgetWishes() {
        wish = nil
        missedWish = nil
    }

    private func decide(_ number: Int) async throws {
        var opening = Opening(inventories, last: last, preferred: nil)
        if opening == .askForDefault {
            let preferred: Result<Inventory.ID?, any Error>
            do { preferred = .success(try await service.defaultInventory()) } catch { preferred = .failure(error) }
            // In the meantime the person can have opened, created or joined one.
            guard number == request, workspace == nil else { return }
            opening = Opening(inventories, last: last, preferred: .some(try preferred.get()))
        }
        if case .open(let inventory) = opening { show(inventory) } else { stage = .choosing }
    }

    // MARK: - Changes in the settings

    /// `new` is what the server has said after a change. A list from before it would bring the old state back.
    func changed(_ new: Inventory) {
        request += 1
        inventories = inventories.map { $0.id == new.id ? new : $0 }
        if let workspace, workspace.inventory.id == new.id { workspace.update(new, among: inventories) }
        remember()
    }

    /// The person has left or deleted an inventory. It goes away at once, also when the server is out of reach by now.
    func lost(_ id: Inventory.ID) {
        request += 1
        inventories.removeAll { $0.id == id }
        if workspace?.inventory.id == id {
            if case .open(let other) = Opening(inventories, last: id, preferred: .some(nil)) {
                show(other)
            } else {
                stage = .choosing
            }
        }
        remember()
    }

    /// The same person has another name now.
    func rename(_ account: Account) {
        self.account = account
    }

    // MARK: - Opening

    /// Opens another inventory at the same tab.
    func open(_ inventory: Inventory) {
        forgetWishes()
        guard inventory.id != workspace?.inventory.id else { return }
        show(inventory)
        remember()
    }

    /// Leads from the root of the open tab to the settings. An item goes away for them, also in a wide window, because
    /// they are no part of it.
    func openSettings() {
        if let navigator { navigator.open(.settings, after: .root(navigator.tab)) }
    }

    /// Leads to the copies of the personal data from wherever the person is. The way back leads there, but an item goes
    /// away as it does for the settings.
    func openCopies() {
        guard let navigator else { return }
        let tab = navigator.tab
        let last = navigator.steps(of: tab, to: navigator.itemBesideList(of: tab)).last
        navigator.open(.personalExport, after: last.map { .step(tab, $0) } ?? .root(tab))
    }

    private func show(_ inventory: Inventory) {
        let place: Navigator.Place? = if case .open(let workspace, let navigator) = stage {
            navigator.place(in: workspace.inventory.id)
        } else {
            takePlace()
        }
        let workspace = Workspace(inventory, among: inventories, active: active, owner: owner, service: service)
        stage = .open(workspace, Navigator(place, in: inventory.id, form: openForm(in: inventory)))
        last = inventory.id
        isChoosing = false
    }

    /// The form that was open in an inventory when the app, the session or the inventory went away.
    private func openForm(in inventory: Inventory) -> Route? {
        guard inventory.canWrite, let form = forms?.reopened(in: inventory.id) else { return nil }
        return switch form {
        case .new(let id): .newItem(NewItem(id: id))
        case .item(let id): .editItem(id: id)
        case .draft(let id): .draft(id: id)
        }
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
