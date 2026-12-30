import InventarioApp
import InventarioCore
import SwiftUI

struct OfficePage<Rows: View>: View {
    @Environment(Office.self) private var office
    let operation: APIOperation
    let id: String
    @ViewBuilder let rows: (OfficeRow) -> Rows
    @State private var record: OfficeRow?
    @State private var failure: Failure?

    var body: some View {
        List {
            Group {
                if let failure {
                    FailureRow(failure) { Task { await load() } }
                } else if let record {
                    rows(record)
                } else {
                    ProgressView()
                }
            }
            .listRowBackground(Color.brandSurface)
        }
        .readableRows()
        .scrollContentBackground(.hidden)
        .pageBackground()
        .navigationTitle(record?.person ?? "")
        .navigationBarTitleDisplayMode(.inline)
        .refreshable { await load() }
        .task(id: office.revision) { await load() }
    }

    private func load() async {
        failure = nil
        do {
            let next = try OfficeRow(await office.connection.api(operation, id)["data"])
            try Task.checkCancellation()
            guard next.id == id else { throw Failure.unexpected }
            record = next
        } catch {
            failure = error as? Failure
        }
    }
}

struct TenantPage: View {
    @Environment(Office.self) private var office
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var typeSize
    let id: String

    private enum Action: Identifiable {
        case edit, suspend, reactivate, delete
        var id: Self { self }
    }

    @State private var action: Action?

    @ViewBuilder private func destination(_ name: LocalizedStringResource, symbol: String) -> some View {
        if typeSize.isAccessibilitySize {
            Text(name).fixedSize(horizontal: false, vertical: true)
        } else {
            Label(name, systemImage: symbol)
        }
    }

    var body: some View {
        OfficePage(operation: OfficeCalls.tenant, id: id) { tenant in
            Section {
                LabeledContent(.Office.tenantSlug, value: tenant["slug"].text)
                if !tenant["domain"].text.isEmpty { LabeledContent(.Office.tenantDomain, value: tenant["domain"].text) }
                if let created = tenant["created_at"].moment {
                    Text(.Office.createdOn(created.formatted(date: .abbreviated, time: .omitted)))
                }
                if let status = tenant.tenantState { NoticeRow(status, detail: .Office.tenantStoppedText) }
            }
            Section {
                NavigationLink(value: OfficeRoute.users(id)) { destination(.Office.users, symbol: "person.2") }
                    .accessibilityIdentifier("tenant-users")
                NavigationLink(value: OfficeRoute.groups(id)) {
                    destination(.Office.inventories, symbol: "shippingbox")
                }
                NavigationLink(value: OfficeRoute.recognition(id)) {
                    destination(.Office.recognition, symbol: "viewfinder")
                }
                .accessibilityIdentifier("tenant-recognition")
            }
            if office.full {
                Section {
                    Button { action = .edit } label: {
                        Text(.Office.edit)
                            .foregroundStyle(Color.primary)
                            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                            .contentShape(.rect)
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("edit-tenant")
                    if tenant.active {
                        Button(role: .destructive) { action = .suspend } label: {
                            Text(.Office.suspendTenant).foregroundStyle(.brandDanger)
                        }
                    } else {
                        Button { action = .reactivate } label: {
                            Text(.Office.reactivate).foregroundStyle(.primary)
                        }
                    }
                    Button(role: .destructive) { action = .delete } label: {
                        Text(.Office.deleteTenant).foregroundStyle(.brandDanger)
                    }
                }
                .sheet(item: $action) { action in
                    switch action {
                    case .edit: TenantForm(tenant: tenant)
                    case .suspend:
                        ReasonSheet(row: tenant, operation: OfficeCalls.suspend, title: .Office.suspendTenant,
                                    explanation: .Office.suspendTenantText)
                    case .reactivate:
                        ReasonSheet(row: tenant, operation: OfficeCalls.reactivate, title: .Office.reactivateTenant,
                                    explanation: .Office.reactivateTenantText)
                    case .delete: DeleteTenant(tenant: tenant) { dismiss() }
                    }
                }
            }
        }
    }
}

struct OfficeUserPage: View {
    let id: String
    @State private var blocking: Bool?

    var body: some View {
        OfficePage(operation: OfficeCalls.user, id: id) { user in
            Section {
                VStack(alignment: .leading, spacing: 4) { PersonDetails(user: user, standalone: true) }
                    .accessibilityIdentifier("user-details")
                LabeledContent(.Office.lastSignIn) {
                    if let seen = user.lastLogin { Text(seen.formatted()) } else { Text(.Office.never) }
                }
                LabeledContent(.Office.openSessions) {
                    Text(.Office.sessionCount(user["active_session_count"].int ?? 0))
                }
                if let created = user["created_at"].moment {
                    LabeledContent(.Office.registered, value: created.formatted(date: .abbreviated, time: .omitted))
                }
                NavigationLink(value: OfficeRoute.tenant(user.tenantID)) { Text(.Office.openTenant) }
            }
            Section {
                ActAsButton(user: user)
                if user.waiting || user.blocked {
                    Button(user.waiting ? .Office.activate : .Office.unblock) { blocking = false }
                }
                if !user.blocked {
                    Button(.Office.block, role: .destructive) { blocking = true }
                        .accessibilityIdentifier("block-user")
                }
            }
            .sheet(isPresented: Binding { blocking != nil } set: { if !$0 { blocking = nil } }) {
                if blocking == true {
                    ReasonSheet(
                        row: user, operation: OfficeCalls.block, title: .Office.block,
                        explanation: user.waiting
                            ? .Office.blockWaitingText(user.person) : .Office.blockText(user.person)
                    )
                } else {
                    ReasonSheet(
                        row: user, operation: OfficeCalls.unblock,
                        title: user.waiting ? .Office.activate : .Office.unblock,
                        explanation: user.waiting ? .Office.activateText(user.person) : .Office.unblockText(user.person)
                    )
                }
            }
            Section {
                let memberships = user["group_memberships"].list
                if memberships.isEmpty { Text(.Office.noMemberships).foregroundStyle(.brandMuted) }
                ForEach(memberships.indices, id: \.self) { index in
                    let group = memberships[index]
                    NavigationLink(value: OfficeRoute.group(group["group_id"].text)) {
                        VStack(alignment: .leading) {
                            Text(verbatim: group["group_name"].text)
                            RoleLabel(value: group["role"].text)
                            if let date = group["joined_at"].moment {
                                Text(.Office.memberSince(date.formatted(date: .abbreviated, time: .omitted)))
                                    .font(.note)
                            }
                        }
                    }
                }
            } header: {
                Text(.Office.inventories)
            }
        }
    }
}
