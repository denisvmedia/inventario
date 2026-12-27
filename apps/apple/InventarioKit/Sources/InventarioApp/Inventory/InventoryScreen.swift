import InventarioCore
import SwiftUI

/// What the settings of an inventory ask the server for.
protocol InventorySettingsService: Sendable {
    func save(_ details: InventoryDetails, of inventory: Inventory) async throws -> Inventory
    func hide(_ sections: Set<InventorySection>, of inventory: Inventory) async throws -> Inventory
    func leave(_ inventory: Inventory) async throws
    func delete(_ inventory: Inventory, password: Secret) async throws
}

extension Connection: InventorySettingsService {}

/// The settings of an inventory: its name, the pages about it, the sections that it shows, and the ways out.
struct InventoryScreen: View {
    private enum Sheet: Identifiable {
        case details, deletion

        var id: Self { self }
    }

    @Environment(\.open) private var open
    @Environment(Home.self) private var home
    @Environment(Banners.self) private var banners: Banners?
    @Environment(Uploads.self) private var uploads: Uploads?
    @State private var sheet: Sheet?
    @State private var isDeleted = false
    @State private var question: Question?
    @State private var submission = Submission()
    @State private var sections = InstantSwitches<InventorySection>()
    private let workspace: Workspace
    private let service: any InventorySettingsService

    init(_ workspace: Workspace, service: (any InventorySettingsService)? = nil) {
        self.workspace = workspace
        self.service = service ?? workspace.connection
    }

    var body: some View {
        let inventory = workspace.inventory
        let parts = InventoryPart.shown(to: inventory.role)
        List {
            Group {
                Section { DetailsRow(inventory: inventory) { sheet = .details } }
                Section {
                    CurrencyRow(inventory: inventory) { open(.currency) }
                    page(.storage, .Inventory.storage, .Inventory.storageHint, "internaldrive", "storage")
                    if parts.contains(.delivery) {
                        page(.delivery, .Inventory.delivery, .Inventory.deliveryHint, "tray.and.arrow.down", "delivery")
                    }
                }
                if parts.contains(.recognition) { administration }
                if parts.contains(.sections) { switches(of: inventory) }
                Section {
                    Button(.Inventory.leaveInventory, role: .destructive) { question = leave(inventory) }
                        .accessibilityIdentifier("leave-inventory")
                    if parts.contains(.delete) {
                        Button(.Inventory.deleteInventory, role: .destructive) { sheet = .deletion }
                            .accessibilityIdentifier("delete-inventory")
                    }
                }
            }
            .listRowBackground(Color.brandSurface)
        }
        .pageList(.Settings.inventorySettings)
        .refreshable { await home.load() }
        // Another member can have changed something, also the role of the person.
        .task { await home.load() }
        .disabled(submission.isBusy)
        .asks($question, with: submission)
        .tellsRefusals(of: sections)
        .sheet(item: $sheet, onDismiss: sheetClosed) { sheet in
            switch sheet {
            case .details: DetailsSheet(service, inventory: inventory) { home.changed($0) }
            case .deletion:
                DeleteInventorySheet(
                    service, person: workspace.connection, inventory: inventory, unsent: unsent.count,
                    reload: { await home.load() }, onDeleted: { isDeleted = true }
                )
            }
        }
    }

    private var administration: some View {
        Section {
            page(.recognition, .Inventory.recognition, .Inventory.recognitionHint, "sparkles", "recognition")
            page(.collectionSet, .Shell.collectionSet, .Shell.collectionSetHint, "books.vertical", "collection-set")
            page(
                .failedJobs, .Inventory.failedJobs, .Inventory.failedJobsHint,
                "exclamationmark.arrow.triangle.2.circlepath", "failed-jobs"
            )
        }
    }

    private func switches(of inventory: Inventory) -> some View {
        Section {
            ForEach(InventorySection.allCases, id: \.self) { section in
                InstantSwitch(
                    title: section.title, id: section, isOn: !inventory.hiddenSections.contains(section),
                    switches: sections, identifier: "section-\(section.rawValue)"
                ) { isShown in
                    try await show(section, isShown)
                }
            }
        } header: {
            SectionName(.Inventory.sections)
        } footer: {
            Text(.Inventory.sectionsHint).foregroundStyle(.brandMuted)
        }
    }

    private func page(
        _ route: Route, _ title: LocalizedStringResource, _ hint: LocalizedStringResource, _ symbol: String,
        _ id: String
    ) -> some View {
        PageRow(title, hint: hint, symbol: symbol) { open(route) }.accessibilityIdentifier(id)
    }

    // MARK: Changes

    /// The files that have not arrived in this inventory yet. Nobody can send them after the person has left it.
    private var unsent: [Upload] { uploads?.files(in: workspace) ?? [] }

    /// The server gets the list of all hidden sections, so this begins with the one from its last answer.
    private func show(_ section: InventorySection, _ isShown: Bool) async throws {
        let inventory = workspace.inventory
        var hidden = inventory.hiddenSections
        if isShown { hidden.remove(section) } else { hidden.insert(section) }
        home.changed(try await service.hide(hidden, of: inventory))
    }

    private func leave(_ inventory: Inventory) -> Question {
        let text = String(localized: .Inventory.leaveInventoryConfirmation(inventory.name))
        let loss = unsent.isEmpty ? "" : "\n\n" + String(localized: .Shell.unsentFilesDeleted(unsent.count))
        return Question(
            title: .Inventory.leaveInventory, text: text + loss, button: .Inventory.leaveInventory
        ) {
            try await service.leave(inventory)
            uploads?.discard(unsent)
            home.lost(inventory.id)
            banners?.show(.Inventory.inventoryLeft)
        }
    }

    /// The page goes away with the inventory, and a sheet that is still open would stay on the screen without it.
    private func sheetClosed() {
        guard isDeleted else { return }
        uploads?.discard(unsent)
        home.lost(workspace.inventory.id)
        banners?.show(.Inventory.inventoryDeleted)
    }
}

/// The picture, the name and the description. A tap changes them.
private struct DetailsRow: View {
    let inventory: Inventory
    let edit: () -> Void

    var body: some View {
        if inventory.canManagePlaces {
            Button(action: edit) {
                HStack(spacing: 12) {
                    details
                    Image(systemName: "pencil").foregroundStyle(.tint).accessibilityHidden(true)
                }
                .contentShape(.rect)
            }
            .accessibilityIdentifier("edit-inventory")
        } else {
            details.accessibilityElement(children: .combine).accessibilityIdentifier("inventory-details")
        }
    }

    private var details: some View {
        Label {
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: inventory.name).font(.headline).foregroundStyle(Color.primary)
                description.font(.note).foregroundStyle(.brandMuted)
            }
        } icon: {
            if inventory.icon.isEmpty {
                Image(systemName: "shippingbox").foregroundStyle(.tint)
            } else {
                Text(verbatim: inventory.icon)
            }
        }
        .labelStyle(.row)
        .multilineTextAlignment(.leading)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var description: Text {
        inventory.description.isBlank ? Text(.Inventory.noDescription) : Text(verbatim: inventory.description)
    }
}

/// The currency. Only somebody who can change it gets a page about it.
private struct CurrencyRow: View {
    let inventory: Inventory
    let open: () -> Void

    var body: some View {
        if inventory.canManagePlaces {
            PageRow(.Shell.currency, detail: state, symbol: Self.symbol, action: open)
                .accessibilityIdentifier("currency")
        } else {
            Label {
                VStack(alignment: .leading, spacing: 2) {
                    Text(.Shell.currency)
                    state.font(.note).foregroundStyle(.brandMuted)
                }
            } icon: {
                Image(systemName: Self.symbol).foregroundStyle(.tint)
            }
            .labelStyle(.row)
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("currency")
        }
    }

    private static let symbol = "eurosign.arrow.circlepath"

    private var state: Text {
        inventory.isMigrating ? Text(.Inventory.currencyChanging) : Text(verbatim: inventory.currency)
    }
}
