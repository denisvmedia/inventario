import InventarioCore
import SwiftUI

/// The failure of a read can be retried. A failed write replaces this page with its result instead.
struct BulkChoices<Value: Sendable, Rows: View>: View {
    @State private var value: Value?
    @State private var failure: Failure?
    @State private var attempt = 0
    let load: () async throws -> Value
    @ViewBuilder let rows: (Value) -> Rows

    var body: some View {
        Group {
            if let value {
                rows(value)
            } else if let failure {
                FailureRow(failure) { attempt += 1 }
            } else {
                ProgressLine()
            }
        }
        .task(id: attempt) {
            failure = nil
            do {
                value = try await load()
            } catch {
                if !Task.isCancelled { failure = error as? Failure ?? .unexpected }
            }
        }
    }
}

struct MoveInventorySheet: View {
    let count: LocalizedStringResource
    let workspace: Workspace
    let apply: (ItemChange) -> Void

    var body: some View {
        NavigationStack {
            BulkChoices {
                try await workspace.connection.inventories().filter { $0.canWrite && $0.id != workspace.inventory.id }
            } rows: { targets in
                ChoicePage(title: .Bulk.moveToInventory, count: targets.count) { text in
                    ForEach(targets.filter { $0.name.isFound(by: text) }) { inventory in
                        NavigationLink(value: inventory) {
                            VStack(alignment: .leading) {
                                Text(verbatim: inventory.name)
                                Text(verbatim: inventory.currency).foregroundStyle(.brandMuted)
                            }
                        }
                        .listRowBackground(Color.brandSurface)
                        .accessibilityIdentifier("destination-\(inventory.id)")
                    }
                    if targets.isEmpty { Text(.Shell.noGroups) }
                }
            }
            .toolbar { BulkCancel() }
            .navigationDestination(for: Inventory.self) { target in
                BulkAreaSheet(workspace: workspace, destination: target, count: count, apply: apply)
            }
        }
    }
}

struct BulkAreaSheet: View {
    @State private var chosen: Area.ID?
    let workspace: Workspace
    var destination: Inventory?
    var count: LocalizedStringResource?
    let apply: (ItemChange) -> Void

    var body: some View {
        if let destination, let count {
            areas(in: destination) {
                Section {
                    Text(.Bulk.moveIntro(String(localized: count), destination.name))
                    if destination.currency != workspace.inventory.currency {
                        Text(.Bulk.moveCurrency(workspace.inventory.currency, destination.currency))
                    }
                }
                .listRowBackground(Color.brandSurface)
            }
        } else {
            NavigationStack {
                areas(in: workspace.inventory) { EmptyView() }
                    .toolbar { BulkCancel() }
            }
        }
    }

    private func areas(in inventory: Inventory, @ViewBuilder head: @escaping () -> some View) -> some View {
        BulkChoices {
            async let places = workspace.connection.locations(of: inventory)
            async let areas = workspace.connection.areas(of: inventory)
            return try await (places, areas)
        } rows: { result in
            let (places, areas) = result
            let title: LocalizedStringResource = destination == nil ? .Items.moveToArea : .Bulk.moveToInventory
            ChoicePage(title: title, count: areas.count) { text in
                head()
                if text.isEmpty { Section { row(Text(.Items.unassigned), nil) } }
                ForEach(places) { location in
                    let matches = areas.filter {
                        $0.location == location.id && ($0.name.isFound(by: text) || location.name.isFound(by: text))
                    }
                    if !matches.isEmpty {
                        Section {
                            ForEach(matches) { area in row(Text(verbatim: area.name), area.id) }
                        } header: {
                            if places.count > 1 { Text(verbatim: location.name) }
                        }
                    }
                }
            }
            .toolbar {
                if let destination {
                    ToolbarItem(placement: .confirmationAction) {
                        Button(.Bulk.move) { apply(.inventory(destination, area: chosen)) }
                            .accessibilityIdentifier("confirm-move")
                    }
                }
            }
        }
    }

    private func row(_ name: Text, _ id: Area.ID?) -> some View {
        ChoiceRow(
            text: name, symbol: id == nil ? "square.dashed" : "mappin.and.ellipse",
            isChosen: destination != nil && chosen == id
        ) {
            if destination == nil { apply(.area(id)) } else { chosen = id }
        }
        .accessibilityIdentifier("bulk-area-\(id ?? "none")")
    }
}
