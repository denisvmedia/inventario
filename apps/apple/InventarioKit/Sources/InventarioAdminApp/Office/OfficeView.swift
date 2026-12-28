import InventarioApp
import InventarioCore
import SwiftUI

struct OfficeView: View {
    @Environment(\.horizontalSizeClass) private var width
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var office: Office
    @SceneStorage private var savedPath: Data?
    @SceneStorage private var savedTab: Int
    @State private var creating = false
    private let account: Account
    private let signOut: () async throws -> Void

    init(
        _ active: Connections.Active, _ account: Account, connections: Connections,
        signOut: @escaping () async throws -> Void
    ) {
        let model = OperatorModel(account) { try await active.connection.operatorProfile() }
        _office = State(initialValue: Office(active.connection, model: model, connections: connections))
        let key = "office.\(active.scope).\(account.id)"
        _savedPath = SceneStorage(key + ".path")
        _savedTab = SceneStorage(wrappedValue: 0, key + ".tab")
        self.account = account
        self.signOut = signOut
    }

    private var wide: Bool { width == .regular && UIDevice.current.userInterfaceIdiom == .pad }

    var body: some View {
        @Bindable var office = office
        Group {
            if wide {
                NavigationSplitView {
                    home.navigationSplitViewColumnWidth(min: 340, ideal: 410, max: 560)
                } detail: {
                    NavigationStack(path: $office.path) {
                        ContentUnavailableView(.Office.office, systemImage: "building.2")
                            .navigationDestination(for: OfficeRoute.self, destination: destination)
                    }
                }
                .navigationSplitViewStyle(.balanced)
            } else {
                NavigationStack(path: $office.path) {
                    home.navigationDestination(for: OfficeRoute.self, destination: destination)
                }
            }
        }
        .onAppear {
            office.tab = OfficeTab(rawValue: savedTab) ?? .tenants
            if let savedPath, let path = try? JSONDecoder().decode([OfficeRoute].self, from: savedPath) {
                office.path = path
            }
        }
        .onChange(of: office.path) { savedPath = try? JSONEncoder().encode(office.path) }
        .onChange(of: office.tab) {
            guard savedTab != office.tab.rawValue else { return }
            savedTab = office.tab.rawValue
            office.path = []
        }
        .task(office.model.load)
        .sheet(isPresented: $creating) { TenantForm(tenant: nil) }
        .fullScreenCover(isPresented: Binding { office.borrowed != nil } set: { _ in }, onDismiss: showExpiry) {
            if let session = office.borrowed {
                ActingView(session: session, office: office)
                    .interactiveDismissDisabled()
            }
        }
        .environment(office)
        .alert(Text(office.notice ?? .Office.office), isPresented: Binding {
            office.notice != nil
        } set: { if !$0 { office.notice = nil } }) {}
    }

    private func showExpiry() {
        guard let message = office.expiryNotice else { return }
        office.expiryNotice = nil
        office.notice = message
    }

    private var home: some View {
        @Bindable var office = office
        return VStack(spacing: 0) {
            Group {
                if typeSize.isAccessibilitySize {
                    picker($office.tab).pickerStyle(.menu)
                } else {
                    picker($office.tab).pickerStyle(.segmented)
                }
            }
            .padding(.horizontal)
            .padding(.vertical, 6)
            .accessibilityIdentifier("office-tabs")
            switch office.tab {
            case .tenants: TenantList(open: { open(.tenant($0.id)) })
            case .groups: OfficeGroups(tenant: "") { open(.group($0.id)) }
            case .jobs: JobList { open(.tenant($0)) }
            }
        }
        .pageBackground()
        .navigationTitle(Text(wide || typeSize.isAccessibilitySize ? office.tab.title : .Office.office))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if office.tab == .tenants && office.full {
                ToolbarItem(placement: .topBarLeading) {
                    Button(.Office.newTenant, systemImage: "plus") { creating = true }
                        .accessibilityIdentifier("new-tenant")
                }
            }
            ToolbarItem(placement: .topBarTrailing) {
                Button { open(.settings) } label: { InitialsBadge(account: account) }
                    .accessibilityLabel(Text(.Office.settings))
                    .accessibilityShowsLargeContentViewer { Label(.Office.settings, systemImage: "person.crop.circle") }
                    .accessibilityIdentifier("account")
            }
        }
    }

    private func picker(_ tab: Binding<OfficeTab>) -> some View {
        Picker(.Office.office, selection: tab) {
            ForEach(OfficeTab.allCases, id: \.self) { tab in Text(tab.title).tag(tab) }
        }
    }

    private func open(_ route: OfficeRoute) { office.path = [route] }

    @ViewBuilder private func destination(_ route: OfficeRoute) -> some View {
        switch route {
        case .settings:
            OperatorPage(account, on: office.connection.endpoint, model: office.model, signOut: signOut)
        case .tenant(let id):
            TenantPage(id: id)
        case .users(let id):
            OfficeUsers(tenant: id).navigationTitle(Text(.Office.users))
        case .groups(let id):
            OfficeGroups(tenant: id) { office.path.append(.group($0.id)) }
                .navigationTitle(Text(.Office.inventories))
        case .recognition(let id):
            ProviderPage(
                ProviderService(office.connection, tenant: id, editable: office.full),
                organization: .init(
                    own: .Office.aiSourceOwn, custom: .Office.aiCustomTenantHint,
                    unavailable: .Office.aiNotAllowedTenants, allow: .Office.aiGroupsAllowed,
                    hint: .Office.aiGroupsAllowedHint
                )
            ).id(office.full)
        case .group(let id): OfficeInventoryPage(id: id)
        case .user(let id): OfficeUserPage(id: id)
        }
    }
}
