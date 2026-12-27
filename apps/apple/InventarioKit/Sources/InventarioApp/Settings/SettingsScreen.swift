import InventarioCore
import SwiftUI

/// The settings of the inventory, the account and the app.
struct SettingsScreen: View {
    private enum Sheet: Identifiable {
        case feedback, deletion

        var id: Self { self }
    }

    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.open) private var open
    @Environment(Home.self) private var home
    @Environment(Person.self) private var person
    @Environment(Banners.self) private var banners: Banners?
    @State private var sheet: Sheet?
    private let workspace: Workspace

    init(_ workspace: Workspace) {
        self.workspace = workspace
    }

    var body: some View {
        List {
            Group {
                account
                inventory
                organize
                data
            }
            .listRowBackground(Color.brandSurface)
            AppSettings(
                server: isBorrowed ? nil : workspace.connection.endpoint, guide: .inventory,
                feedback: { sheet = .feedback }, open: { open($0 == .lock ? .appLock : .about) }
            )
            if !isBorrowed { end.listRowBackground(Color.brandSurface) }
        }
        .pageList(.Shell.settings)
        .task(id: workspace.version) { await person.load() }
        .sheet(item: $sheet) { sheet in
            switch sheet {
            case .feedback: FeedbackSheet(workspace.connection) { banners?.show(.Settings.feedbackSent) }
            case .deletion: DeleteAccountSheet(workspace.connection) { open(.personalExport) }
            }
        }
    }

    /// Whether an operator uses the account of somebody else. They end that where they have begun it.
    private var isBorrowed: Bool { workspace.active.isBorrowed }

    // MARK: Sections

    private var account: some View {
        Section {
            Button { open(.account) } label: {
                HStack(spacing: 16) {
                    let layout = typeSize.isAccessibilitySize
                        ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8))
                        : AnyLayout(HStackLayout(spacing: 16))
                    layout {
                        InitialsBadge(account: home.account, size: 52)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(verbatim: home.account.displayName).font(.headline).foregroundStyle(Color.primary)
                            Text(.Settings.accountHint).font(.note).foregroundStyle(.brandMuted)
                        }
                        .multilineTextAlignment(.leading)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    PageArrow()
                }
                .padding(.vertical, 4)
                .contentShape(.rect)
            }
            .accessibilityIdentifier("open-account")
        }
    }

    private var inventory: some View {
        Section {
            Button { home.isChoosing = true } label: {
                HStack(spacing: 12) {
                    Label {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(verbatim: workspace.inventory.name).foregroundStyle(Color.primary)
                            Text(workspace.canWrite ? .Settings.currentInventory : .Shell.readOnly)
                                .font(.note)
                                .foregroundStyle(.brandMuted)
                        }
                    } icon: {
                        if workspace.inventory.icon.isEmpty {
                            Image(systemName: "shippingbox").foregroundStyle(.tint)
                        } else {
                            Text(verbatim: workspace.inventory.icon)
                        }
                    }
                    .labelStyle(.row)
                    .multilineTextAlignment(.leading)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    Image(systemName: "chevron.up.chevron.down")
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(.brandMuted)
                        .accessibilityHidden(true)
                }
                .contentShape(.rect)
            }
            .accessibilityIdentifier("open-inventories")
            page(
                .inventory, .Settings.inventorySettings, .Settings.inventorySettingsHint, "gearshape",
                "inventory-settings"
            )
            page(.members, .Settings.members, .Settings.membersHint, "person.2", "members")
            page(.notifications, .Settings.notifications, .Settings.notificationsHint, "bell", "notifications")
        } header: {
            SectionName(.Settings.settingsInventory)
        }
    }

    private var organize: some View {
        Section {
            page(.tags, .Settings.webTags, nil, "tag", "tags")
            page(.itemTypes, .Settings.webItemTypes, nil, "square.grid.2x2", "item-types")
            page(.sellers, .Settings.webSellers, nil, "storefront", "sellers")
            page(.customFields, .Settings.webCustomFields, nil, "list.bullet.rectangle", "custom-fields")
            page(.savedViews, .Settings.savedViews, nil, "bookmark", "saved-views")
        } header: {
            SectionName(.Settings.organize)
        }
    }

    private var data: some View {
        Section {
            page(.reports, .Settings.reports, .Settings.reportsHint, "chart.bar", "reports")
            page(
                .labels(.areas(workspace.areas.map(\.id))), .Settings.areaLabels, .Settings.areaLabelsHint, "qrcode",
                "area-labels"
            )
            if workspace.canManagePlaces {
                page(.backups, .Settings.webBackups, .Settings.backupsHint, "externaldrive", "backups")
            }
            if workspace.canWrite {
                page(.trash, .Settings.trash, .Settings.trashDescription, "trash", "trash")
            }
        } header: {
            SectionName(.Settings.settingsData)
        }
    }

    private var end: some View {
        Section {
            SignOutButton()
            Button(.Settings.deleteAccount, role: .destructive) { sheet = .deletion }
                .accessibilityIdentifier("delete-account")
        } header: {
            SectionName(.Settings.settingsAccount)
        }
    }

    private func page(
        _ route: Route, _ title: LocalizedStringResource, _ hint: LocalizedStringResource?, _ symbol: String,
        _ id: String
    ) -> some View {
        PageRow(title, detail: hint.map { Text($0) }, symbol: symbol) { open(route) }
            .accessibilityIdentifier(id)
    }
}
