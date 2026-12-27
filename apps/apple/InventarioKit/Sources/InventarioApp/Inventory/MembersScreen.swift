import InventarioCore
import SwiftUI

/// What the pages about the members ask the server for.
protocol MemberService: Sendable {
    func members(of inventory: Inventory) async throws -> [Member]
    func give(_ role: Role, to member: Member.ID, in inventory: Inventory) async throws
    func remove(_ member: Member.ID, from inventory: Inventory) async throws
    func invitations(to inventory: Inventory) async throws -> [SentInvitation]
    func invite(as role: Role, email: String?, to inventory: Inventory) async throws -> SentInvitation
    func sendAgain(_ invitation: SentInvitation.ID, to inventory: Inventory) async throws
    func withdraw(_ invitation: SentInvitation.ID, to inventory: Inventory) async throws
}

extension Connection: MemberService {}

/// Who has access to an inventory, and who is invited.
struct Membership: Sendable, Equatable {
    let members: [Member]
    /// Empty for somebody who does not manage the members. The server tells them nothing.
    let invitations: [SentInvitation]

    init(of inventory: Inventory, from service: any MemberService) async throws {
        async let members = service.members(of: inventory)
        async let invitations = inventory.canManagePlaces ? service.invitations(to: inventory) : []
        (self.members, self.invitations) = try await (members, invitations)
    }
}

/// The members of the inventory with their roles, and the invitations that nobody has used yet.
struct MembersScreen: View {
    private enum Sheet: Identifiable {
        case member(Member), invitation

        var id: String { if case .member(let member) = self { member.id } else { "" } }
    }

    @Environment(Home.self) private var home
    @Environment(Banners.self) private var banners: Banners?
    @State private var loader: PageLoader<Membership>
    @State private var submission = Submission()
    @State private var question: Question?
    @State private var sheet: Sheet?
    private let workspace: Workspace
    private let service: any MemberService

    init(_ workspace: Workspace, service: (any MemberService)? = nil) {
        self.workspace = workspace
        let service = service ?? workspace.connection
        self.service = service
        _loader = State(initialValue: PageLoader { try await Membership(of: workspace.inventory, from: service) })
    }

    var body: some View {
        let inventory = workspace.inventory
        AccountPage(title: .Settings.members, workspace: workspace, loader: loader) { membership in
            if inventory.canManagePlaces {
                Section {
                    Button(.Inventory.invite, systemImage: "person.badge.plus") { sheet = .invitation }
                        .labelStyle(.row)
                        .accessibilityIdentifier("invite")
                }
            }
            Section { ForEach(membership.members) { row(of: $0, in: inventory) } }
            if !membership.invitations.isEmpty {
                Section {
                    ForEach(membership.invitations) { row(of: $0, to: inventory) }
                } header: {
                    SectionName(.Inventory.pendingInvites)
                }
            }
        }
        .disabled(submission.isBusy)
        .asks($question, with: submission)
        // After a refusal, the page or the role of the person may be old.
        .onChange(of: loader.failure) { if loader.failure == .forbidden { Task { await home.load() } } }
        .onChange(of: submission.failure) { if submission.failure != nil { Task { await loader.load() } } }
        .sheet(item: $sheet) { sheet in
            switch sheet {
            case .member(let member): MemberSheet(service, member: member, inventory: inventory, onChange: changed)
            case .invitation:
                InviteSheet(
                    service, inventory: inventory, endpoint: workspace.connection.endpoint, onChange: changed
                )
            }
        }
    }

    private func row(of member: Member, in inventory: Inventory) -> some View {
        let isOwn = member.id == home.account.id
        let canChange = inventory.role?.canChange(member: member.role, own: isOwn) ?? false
        return MemberRow(member: member, isOwn: isOwn, open: canChange ? { sheet = .member(member) } : nil)
    }

    private func row(of invitation: SentInvitation, to inventory: Inventory) -> some View {
        InvitationRow(
            invitation: invitation, link: try? workspace.connection.endpoint.site(["invite", invitation.token])
        ) {
            run(.Inventory.inviteSent) { try await service.sendAgain(invitation.id, to: inventory) }
        } withdraw: {
            run(.Inventory.inviteRevoked) { try await service.withdraw(invitation.id, to: inventory) }
        }
    }

    private func run(_ message: LocalizedStringResource, _ request: @escaping () async throws -> Void) {
        submission.run(request) { changed(message) }
    }

    /// `message` is nil when the server has refused something, because the page may be old then.
    private func changed(_ message: LocalizedStringResource?) {
        if let message { banners?.show(message) }
        Task { await loader.load() }
    }
}

private struct MemberRow: View {
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(Person.self) private var person: Person?
    let member: Member
    let isOwn: Bool
    /// Nil when the person cannot change this member.
    let open: (() -> Void)?

    var body: some View {
        Group {
            if let open {
                Button(action: open) {
                    HStack(spacing: 12) {
                        content
                        PageArrow()
                    }
                    .contentShape(.rect)
                }
            } else {
                content.accessibilityElement(children: .combine)
            }
        }
        .accessibilityIdentifier("member-\(member.id)")
    }

    private var content: some View {
        let layout = typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8)) : AnyLayout(HStackLayout(spacing: 12))
        return layout {
            // The badge has the photo of the signed-in person, whoever the account is.
            InitialsBadge(account: member.account, size: 40).environment(isOwn ? person : nil)
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: name).foregroundStyle(Color.primary)
                if member.account.displayName != member.account.email {
                    Text(verbatim: member.account.email).font(.note).foregroundStyle(.brandMuted)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            // The line would begin at the letters of the badge, because they are the first text.
            .alignmentGuide(.listRowSeparatorLeading) { $0[.leading] }
            if let role = member.role { Text(role.title).font(.note).foregroundStyle(.brandMuted) }
        }
        .multilineTextAlignment(.leading)
    }

    private var name: String {
        let name = member.account.displayName
        return isOwn ? String(localized: .Inventory.memberYou(name)) : name
    }
}

/// An invitation. A tap shows what the person can do with it.
private struct InvitationRow: View {
    let invitation: SentInvitation
    let link: URL?
    let sendAgain: () -> Void
    let withdraw: () -> Void

    var body: some View {
        Menu {
            if let link {
                ShareLink(item: link) { Label(.Inventory.shareLink, systemImage: "square.and.arrow.up") }
                    .accessibilityIdentifier("share-invitation")
            }
            if invitation.email != nil {
                Button(.Inventory.resendInvite, systemImage: "envelope", action: sendAgain)
                    .accessibilityIdentifier("send-again")
            }
            Button(.Inventory.revokeInvite, systemImage: "trash", role: .destructive, action: withdraw)
                .accessibilityIdentifier("withdraw")
        } label: {
            HStack(spacing: 12) {
                Label {
                    VStack(alignment: .leading, spacing: 2) {
                        name.foregroundStyle(Color.primary)
                        Text(verbatim: invitation.details).font(.note).foregroundStyle(.brandMuted)
                    }
                } icon: {
                    Image(systemName: invitation.email == nil ? "link" : "envelope").foregroundStyle(.tint)
                }
                .labelStyle(.row)
                .frame(maxWidth: .infinity, alignment: .leading)
                Image(systemName: "ellipsis").foregroundStyle(.tint).accessibilityHidden(true)
            }
            .multilineTextAlignment(.leading)
            .contentShape(.rect)
        }
        .accessibilityIdentifier("invitation")
    }

    private var name: Text { invitation.email.map { Text(verbatim: $0) } ?? Text(.Common.inviteLink) }
}

extension SentInvitation {
    /// The role, and until when it works. That can be the next day, so the time counts.
    var details: String {
        let role = role.map { String(localized: $0.title) }
        guard let end = expires?.moment else { return role ?? "" }
        return role.map { String(localized: .Inventory.inviteDetails($0, end)) } ?? end
    }
}
