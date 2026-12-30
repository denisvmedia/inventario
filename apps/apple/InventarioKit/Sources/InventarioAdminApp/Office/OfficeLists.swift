import InventarioApp
import InventarioCore
import SwiftUI

struct TenantList: View {
    var all: (() -> Void)?
    let open: (OfficeRow) -> Void

    var body: some View {
        OfficeRows(list: .tenants) {
            if let all { Button(.Office.allTenants, action: all) }
        } row: { tenant in
            OfficeLink { open(tenant) } content: {
                Text(verbatim: tenant.name).font(.headline)
                if let state = tenant.tenantState { Text(state).foregroundStyle(.brandDanger) }
                let domain = tenant["domain"].text
                Text(verbatim: domain.isEmpty ? tenant["slug"].text : domain)
                Text(.Office.userCount(tenant["user_count"].int ?? 0))
                Text(.Office.inventoryCount(tenant["group_count"].int ?? 0))
            }
            .accessibilityIdentifier("tenant")
        }
    }
}

struct OfficeGroups: View {
    let tenant: String
    let open: (OfficeRow) -> Void
    @State private var status = ""

    var body: some View {
        OfficeRows(list: .groups(tenant), filter: status) {
            Picker(.Office.filterStatus, selection: $status) {
                Text(.Office.filterAll).tag("")
                Text(.Office.filterActive).tag("active")
                Text(.Office.beingDeleted).tag("pending_deletion")
            }
        } row: { group in
            OfficeLink { open(group) } content: {
                Text(verbatim: group.name).font(.headline)
                if !group.active { Text(.Office.beingDeleted).foregroundStyle(.brandDanger) }
                if tenant.isEmpty { Text(verbatim: group["tenant"]["name"].text) }
                Text(.Office.memberCount(group["member_count"].int ?? 0))
                Text(verbatim: group["currency"].text)
            }
        }
    }
}

struct OfficeUsers: View {
    @Environment(Office.self) private var office
    let tenant: String
    @State private var status = ""

    var body: some View {
        OfficeRows(list: .users(tenant), filter: status) {
            Picker(.Office.filterStatus, selection: $status) {
                Text(.Office.filterAll).tag("")
                Text(.Office.filterActive).tag("true")
                Text(.Office.filterInactive).tag("false")
            }
        } row: { user in
            OfficeLink { office.path.append(.user(user.id)) } content: {
                PersonDetails(user: user)
                if let seen = user.lastLogin {
                    Text(.Office.signedInOn(seen.formatted()))
                } else {
                    Text(.Office.neverSignedIn)
                }
            }
            .accessibilityIdentifier("tenant-user")
        }
    }
}

struct PersonDetails: View {
    let user: OfficeRow
    // A user link combines the row into one label, including the address. On the
    // detail page VoiceOver can reach the address separately, even without a name.
    var standalone = false

    private var address: some View {
        Text(verbatim: user.email)
            .accessibilityLabel(Text(.Shared.email), isEnabled: standalone)
            .accessibilityValue(Text(verbatim: user.email), isEnabled: standalone)
    }

    var body: some View {
        if user.person == user.email {
            address.font(.headline)
        } else {
            Text(verbatim: user.person).font(.headline)
            address
        }
        if user.waiting { Text(.Office.userUnconfirmed).foregroundStyle(.brandDanger) }
        if user.blocked { Text(.Office.userBlocked).foregroundStyle(.brandDanger) }
        if user.systemAdmin { Text(.Office.systemAdministrator) }
    }
}

struct OfficeLink<Content: View>: View {
    let open: () -> Void
    @ViewBuilder let content: Content

    var body: some View {
        Button(action: open) {
            HStack {
                VStack(alignment: .leading, spacing: 3) { content }
                    .font(.subheadline)
                    .multilineTextAlignment(.leading)
                    .frame(maxWidth: .infinity, alignment: .leading)
                Image(systemName: "chevron.right").foregroundStyle(.brandMuted).accessibilityHidden(true)
            }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
    }
}

/// A changed search forgets the old results. Coming back from an edit asks again for the pages already on screen.
struct OfficeRows<Header: View, Row: View>: View {
    @Environment(Office.self) private var office
    @Environment(\.dynamicTypeSize) private var typeSize
    let list: OfficeList
    var filter = ""
    var excluding: Set<String> = []
    var empty: LocalizedStringResource?
    @ViewBuilder let header: Header
    @ViewBuilder let row: (OfficeRow) -> Row
    @State private var search = ""
    @State private var pager = OfficePager()

    private var query: OfficePager.Query {
        .init(list: list, search: search, filter: filter, excluding: excluding)
    }

    var body: some View {
        Group {
            if let prompt = list.prompt {
                rows.searchable(text: Binding {
                    search
                } set: { search = String($0.prefix(100)) }, placement: .navigationBarDrawer(displayMode: .always),
                // At accessibility sizes the selected tab already names the search scope.
                prompt: typeSize.isAccessibilitySize && list == .tenants ? nil : Text(prompt))
            } else {
                rows
            }
        }
        .task(id: query) { await load() }
        .onChange(of: office.revision) { Task { await load() } }
        .refreshable { await load() }
    }

    private var rows: some View {
        List {
            Group {
                header
                ForEach(pager.entries) { entry in row(entry) }
                if let failure = pager.failure {
                    FailureRow(failure) { Task { await load() } }
                } else if pager.more {
                    // Keep the task in the hierarchy while it runs, even when it sets busy.
                    ProgressView().task(id: pager.pages) { await load(next: true) }
                } else if pager.busy {
                    ProgressView()
                } else if pager.entries.isEmpty {
                    Text(empty ?? list.empty).foregroundStyle(.brandMuted)
                }
            }
            .listRowBackground(Color.brandSurface)
        }
        .scrollContentBackground(.hidden)
        .pageBackground()
        .scrollDismissesKeyboard(.immediately)
    }

    private func load(next: Bool = false) async {
        let request = query
        await pager.load(request, next: next) { page in
            try await list.load(office.connection, page: page, search: request.search, filter: request.filter)
        }
    }
}
