import Foundation
import Synchronization
import Testing

@testable import InventarioApp
@testable import InventarioCore

@Suite(.timeLimit(.minutes(1)))
struct InventorySettingsTests {
    private let house = Inventory.sample("home")
    private let office = Inventory.sample("office")
    private let device = InventarioAppTests.Device()

    // MARK: - What each role sees

    @Test(arguments: [
        (nil, [InventoryPart.details, .currency, .storage, .leave]),
        (.viewer, [.details, .currency, .storage, .leave]),
        (.user, [.details, .currency, .storage, .delivery, .leave]),
        (.admin, [
            .details, .currency, .storage, .delivery, .recognition, .collectionSet, .failedJobs, .sections, .leave
        ]),
        (.owner, InventoryPart.allCases)
    ] as [(Role?, [InventoryPart])])
    func aRoleSeesItsPartOfTheSettings(role: Role?, parts: [InventoryPart]) {
        #expect(InventoryPart.shown(to: role) == parts)
    }

    /// The server refuses the list to everybody else.
    @Test(arguments: [(Role.viewer, false), (.user, false), (.admin, true), (.owner, true)])
    func onlyWhoManagesTheMembersSeesTheInvitations(role: Role, sees: Bool) async throws {
        let service = StubMembers()

        let membership = try await Membership(of: .sample("home", role: role), from: service)

        #expect(membership.members == [.sample])
        #expect(membership.invitations == (sees ? [.sample] : []))
        #expect(service.requests.contains("invitations") == sees)
    }

    /// Without the invitations, the page would look as if there were none.
    @Test
    func aFailureOfOneListIsAFailureOfThePage() async throws {
        let service = StubMembers(failure: .server)

        await #expect(throws: Failure.server) { try await Membership(of: house, from: service) }
    }

    // MARK: - The forms

    @Test
    func anInvitationIsForAnEditorWithALinkAtFirst() {
        var form = InviteForm()
        #expect(form.role == .user)
        #expect(!form.isByEmail)
        #expect(!form.isEdited)

        form.email = "new"
        #expect(form.isEmailWrong)
        form.email = "new@example.org"
        #expect(form.isByEmail && !form.isEmailWrong)
        form.email = "  "
        #expect(!form.isByEmail && !form.isEmailWrong)
    }

    @Test
    func theNameAndTheDescriptionHaveTheLimitsOfTheServer() {
        var form = DetailsForm(house)
        #expect(form.details != nil)
        form.name = String(repeating: "a", count: 120)
        form.description = String(repeating: "b", count: 220)
        #expect(form.name.count == 100)
        #expect(form.description.count == 200)

        form.name = " "
        #expect(form.details == nil)
    }

    @Test(arguments: [
        (Failure.lastOwner, "This is the last owner. Make somebody else an owner first."),
        (.lastMember, "This is the last member. Delete the inventory instead."),
        (.inventoryDeleted, "This inventory is being deleted, so nobody can join or change it.")
    ])
    func aRefusalHasItsText(failure: Failure, text: String) {
        #expect(String(localized: failure.text) == text)
    }

    // MARK: - The list of the inventories

    @Test
    func aChangeIsThereAtOnceAndAfterARestart() async throws {
        let home = try await device.home(StubInventories(house))
        await home.load()
        let workspace = try #require(home.workspace)
        let changed = house.hiding([.maintenance])

        home.changed(changed)

        #expect(home.workspace === workspace)
        #expect(workspace.inventory.hiddenSections == [.maintenance])
        #expect(home.inventories == [changed])
        #expect(try await device.home(StubInventories()).workspace?.inventory == changed)
    }

    /// The switch would move back by itself.
    @Test
    func aListFromBeforeAChangeDoesNotCount() async throws {
        let service = StubInventories(house)
        let home = try await device.home(service)
        await home.load()
        let hold = Hold()
        service.change { $0.beforeList = hold.wait }
        let late = Task { await home.load() }
        try await wait { service.now.listRequests == 2 }

        home.changed(house.hiding([.loans]))
        hold.end()
        await late.value

        #expect(home.workspace?.inventory.hiddenSections == [.loans])
    }

    /// Without a request, because the server can be out of reach by now.
    @Test
    func aLostInventoryLeadsToTheChoice() async throws {
        let service = StubInventories(house, office, .sample("cabin"))
        let home = try await device.home(service)
        await home.load()
        home.open(house)
        let requests = service.now.listRequests

        home.lost(house.id)

        #expect({ if case .choosing = home.stage { true } else { false } }())
        #expect(home.inventories.map(\.id) == ["office", "cabin"])
        #expect(service.now.listRequests == requests)
        let next = try await device.home(StubInventories())
        #expect(next.workspace == nil)
    }

    @Test
    func theOnlyOtherInventoryOpensAfterALostOne() async throws {
        let home = try await device.home(StubInventories(house, office))
        await home.load()
        home.open(house)
        home.openSettings()

        home.lost(house.id)

        #expect(home.workspace?.inventory == office)
        #expect(home.navigator?.path(of: .items) == [])
    }

    @Test
    func theLastInventoryLeavesNothingBehind() async throws {
        let home = try await device.home(StubInventories(house))
        await home.load()

        home.lost(house.id)

        #expect(home.workspace == nil)
        #expect(home.inventories.isEmpty)
    }
}

/// The members of an inventory without a server.
nonisolated final class StubMembers: MemberService {
    private let failure: Failure?
    private let log = Mutex<[String]>([])

    var requests: [String] { log.withLock { $0 } }

    /// `failure` is the answer to the question for the invitations.
    init(failure: Failure? = nil) {
        self.failure = failure
    }

    private func note(_ request: String) { log.withLock { $0.append(request) } }

    func members(of inventory: Inventory) async throws -> [Member] {
        note("members")
        return [.sample]
    }

    func invitations(to inventory: Inventory) async throws -> [SentInvitation] {
        note("invitations")
        if let failure { throw failure }
        return [.sample]
    }

    func invite(as role: Role, email: String?, to inventory: Inventory) async throws -> SentInvitation { .sample }
    func give(_ role: Role, to member: Member.ID, in inventory: Inventory) async throws {}
    func remove(_ member: Member.ID, from inventory: Inventory) async throws {}
    func sendAgain(_ invitation: SentInvitation.ID, to inventory: Inventory) async throws {}
    func withdraw(_ invitation: SentInvitation.ID, to inventory: Inventory) async throws {}
}

extension Member {
    nonisolated static let sample = Member(
        account: Account(id: "two", name: "Another Person", email: "another@example.org"), role: .user
    )
}

extension SentInvitation {
    nonisolated static let sample = SentInvitation(
        id: "1", token: "made-up-token-0123456789", email: nil, role: .user, expires: nil
    )
}

extension Inventory {
    fileprivate func hiding(_ sections: Set<InventorySection>) -> Inventory {
        Inventory(
            id: id, slug: slug, name: name, icon: icon, description: description, currency: currency, role: role,
            hiddenSections: sections, isMigrating: isMigrating
        )
    }
}
