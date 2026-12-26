import InventarioCore
import SwiftUI

/// Changes the role of a member, or takes the access away.
struct MemberSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var role: Role?
    @State private var submission = Submission()
    @State private var removal = Submission()
    @State private var question: Question?
    private let service: any MemberService
    private let member: Member
    private let inventory: Inventory
    private let onChange: (LocalizedStringResource?) -> Void

    /// `onChange` gets what has happened, or nil after a refusal.
    init(
        _ service: any MemberService, member: Member, inventory: Inventory,
        onChange: @escaping (LocalizedStringResource?) -> Void
    ) {
        self.service = service
        self.member = member
        self.inventory = inventory
        self.onChange = onChange
        _role = State(initialValue: member.role)
    }

    var body: some View {
        SheetPage(
            title: .Inventory.changeRole, isBusy: submission.isBusy || removal.isBusy, isEdited: role != member.role,
            error: submission.failure?.text, focus: Int?.none
        ) {
            Section { person }.listRowBackground(Color.brandSurface)
            RolePicker(roles: inventory.role?.gives ?? [], role: $role)
            if let failure = submission.failure { Section { ErrorRow(failure.text) } }
            Section {
                Button(.Inventory.removeMember, role: .destructive) { question = removeMember }
                    .accessibilityIdentifier("remove-member")
            }
            .listRowBackground(Color.brandSurface)
        } action: {
            MainButton(.Common.save, isBusy: submission.isBusy, action: save)
                .disabled((role == nil || role == member.role) && !submission.isBusy)
        }
        .asks($question, with: removal)
        .onChange(of: role, submission.reset)
        // The member can be gone, or somebody else has changed the role.
        .onChange(of: submission.failure) { if submission.failure != nil { onChange(nil) } }
        .onChange(of: removal.failure) { if removal.failure != nil { onChange(nil) } }
    }

    private var person: some View {
        let layout = typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8)) : AnyLayout(HStackLayout(spacing: 12))
        return layout {
            InitialsBadge(account: member.account, size: 40).environment(Person?.none)
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: member.account.displayName).font(.headline)
                if member.account.displayName != member.account.email {
                    Text(verbatim: member.account.email).font(.note).foregroundStyle(.brandMuted)
                }
            }
        }
        .accessibilityElement(children: .combine)
    }

    private func save() {
        guard let role else { return }
        submission.run { [service, member, inventory] in
            try await service.give(role, to: member.id, in: inventory)
        } onSuccess: {
            dismiss()
            onChange(.Account.changesSaved)
        }
    }

    private var removeMember: Question {
        Question(
            title: .Inventory.removeMember,
            text: String(localized: .Inventory.removeMemberConfirmation(member.account.displayName)),
            button: .Inventory.removeMember
        ) {
            try await service.remove(member.id, from: inventory)
            dismiss()
            onChange(.Inventory.memberRemoved)
        }
    }
}
