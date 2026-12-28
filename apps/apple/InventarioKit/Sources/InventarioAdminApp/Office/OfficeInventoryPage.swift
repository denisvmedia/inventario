import InventarioApp
import InventarioCore
import SwiftUI

struct RoleLabel: View {
    let value: String

    var body: some View {
        switch Role(rawValue: value) {
        case .viewer: Text(.Office.roleViewer)
        case .user: Text(.Office.roleUser)
        case .admin: Text(.Office.roleAdmin)
        case .owner: Text(.Office.roleOwner)
        case nil: Text(verbatim: value)
        }
    }
}

struct OfficeInventoryPage: View {
    @Environment(Office.self) private var office
    @Environment(\.dismiss) private var dismiss
    let id: String
    @State private var members: [OfficeRow]?
    @State private var failure: Failure?
    @State private var action: Action?

    private enum Action: Identifiable {
        case add, role(OfficeRow), remove(OfficeRow), delete

        var id: String {
            switch self {
            case .add: "add"
            case .role(let member): "role-\(member.id)"
            case .remove(let member): "remove-\(member.id)"
            case .delete: "delete"
            }
        }
    }

    var body: some View {
        OfficePage(operation: OfficeCalls.group, id: id) { group in
            Section {
                LabeledContent(.Office.currency, value: group["currency"].text)
                if let created = group["created_at"].moment {
                    Text(.Office.createdOn(created.formatted(date: .abbreviated, time: .omitted)))
                }
                if !group.active { NoticeRow(.Office.inventoryBeingDeleted) }
                NavigationLink(value: OfficeRoute.tenant(group.tenantID)) {
                    LabeledContent(.Office.tenant, value: group["tenant"]["name"].text)
                }
            }
            Section {
                if let failure {
                    FailureRow(failure) { Task { await loadMembers() } }
                } else if let members {
                    if members.isEmpty { Text(.Office.usersEmpty) }
                    ForEach(members) { member in
                        memberRow(member, editable: group.active)
                    }
                    if group.active { Button(.Office.addMember) { action = .add } }
                } else {
                    ProgressView()
                }
            } header: {
                Text(.Office.members)
            }
            .sheet(item: $action) { sheet($0, group: group) }
            if group.active {
                Button(.Office.deleteInventory, role: .destructive) { action = .delete }
            }
        }
        .task(id: office.revision) { await loadMembers() }
    }

    private func memberRow(_ member: OfficeRow, editable: Bool) -> some View {
        let user = member["user"]
        let name = user["name"].text
        return Menu {
            Button(.Office.openUser) { office.path.append(.user(member["member_user_id"].text)) }
            if editable {
                Button(.Office.changeRole) { action = .role(member) }
                Button(.Office.removeMember, role: .destructive) { action = .remove(member) }
            }
        } label: {
            VStack(alignment: .leading) {
                if !name.isEmpty { Text(verbatim: name).font(.headline) }
                Text(verbatim: user["email"].text)
                RoleLabel(value: member["role"].text).foregroundStyle(.brandMuted)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder private func sheet(_ action: Action, group: OfficeRow) -> some View {
        switch action {
        case .add:
            AddMember(group: group, present: Set((members ?? []).map { $0["member_user_id"].text }))
        case .role(let member):
            MemberForm(group: group, member: member)
        case .remove(let member):
            OfficeForm(title: .Office.removeMember, danger: true) {
                Text(.Office.removeMemberConfirmation(member["user"]["email"].text))
            } submit: {
                _ = try await office.connection.api(OfficeCalls.remove, id, member["member_user_id"].text)
            }
        case .delete:
            OfficeForm(title: .Office.deleteInventory, danger: true) { dismiss() } fields: {
                Text(.Office.officeDeleteInventoryText(group.name))
            } submit: {
                _ = try await office.connection.api(OfficeCalls.deleteGroup, id)
            }
        }
    }

    private func loadMembers() async {
        failure = nil
        do {
            let rows = try await office.connection.api(OfficeCalls.members, id).rows().map(OfficeRow.init)
            try Task.checkCancellation()
            members = rows
        } catch {
            failure = error as? Failure
        }
    }
}

private struct AddMember: View {
    @Environment(\.dismiss) private var dismiss
    let group: OfficeRow
    let present: Set<String>
    @State private var chosen: OfficeRow?

    var body: some View {
        if let chosen {
            MemberForm(group: group, user: chosen)
        } else {
            NavigationStack {
                OfficeRows(list: .users(group.tenantID), excluding: present, empty: .Office.nobodyToAdd) {
                    EmptyView()
                } row: { user in
                    OfficeLink { chosen = user } content: { PersonDetails(user: user) }
                }
                .navigationTitle(Text(.Office.addMember))
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button(.Shared.cancel, role: .cancel) { dismiss() }
                    }
                }
            }
        }
    }
}

private struct MemberForm: View {
    @Environment(Office.self) private var office
    let group: OfficeRow
    var user: OfficeRow?
    var member: OfficeRow?
    @State private var role = Role.viewer

    var body: some View {
        OfficeForm(
            title: user == nil ? .Office.changeRole : .Office.addMember,
            valid: role.rawValue != member?["role"].text
        ) {
            if let user { Text(verbatim: user.person) }
            if let member { Text(verbatim: member["user"]["email"].text) }
            Picker(.Shared.role, selection: $role) {
                ForEach(Role.allCases, id: \.self) { role in RoleLabel(value: role.rawValue).tag(role) }
            }
            .pickerStyle(.inline)
        } submit: {
            if let user {
                _ = try await office.connection.api(
                    OfficeCalls.add, group.id, body: ["userID": .text(user.id), "role": .text(role.rawValue)]
                )
            } else if let member {
                _ = try await office.connection.api(
                    OfficeCalls.change, group.id, member["member_user_id"].text, body: ["role": .text(role.rawValue)]
                )
            }
        }
        .onAppear { role = Role(rawValue: member?["role"].text ?? "") ?? .viewer }
    }
}
