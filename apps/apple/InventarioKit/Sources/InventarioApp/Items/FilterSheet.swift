import InventarioCore
import SwiftUI

/// The order and all filters of a list. Each choice applies at once, so the list behind the sheet and the count on the
/// button follow it.
struct FilterSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.frameLayout) private var layout
    @Environment(VisitSettings.self) private var visit: VisitSettings?
    @ChosenShape(.items) private var shape
    @AppStorage(ItemList.keyOfGroups) private var isGrouped = true
    let list: ItemList
    let workspace: Workspace
    let openArchive: (CatalogQuery) -> Void

    var body: some View {
        NavigationStack {
            Form {
                Group {
                    look
                    subjects
                    more
                    gaps
                }
                .listRowBackground(Color.brandSurface)
            }
            .listSectionSpacing(.compact)
            .contentMargins(.top, 4, for: .scrollContent)
            .scrollEdgeEffectStyle(.hard, for: .bottom)
            .scrollContentBackground(.hidden)
            .pageBackground()
            .navigationTitle(Text(.Items.filtersAndSort))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(role: .close) { dismiss() }.accessibilityIdentifier("close")
                }
            }
            .safeAreaBar(edge: .bottom) {
                FilterFooter(text: count, canReset: list.filterCount > 0) {
                    var next = start
                    next.search = query.search
                    list.search(next)
                } done: {
                    dismiss()
                }
            }
            .withoutKeyboard()
        }
        // At half the height of an iPad, the sheet would end before the first filter.
        .presentationDetents(typeSize.isAccessibilitySize || layout.isWide ? [.large] : [.medium, .large])
    }

    private var query: CatalogQuery { list.query }
    private var start: CatalogQuery { list.start }

    private func value<Value>(_ path: WritableKeyPath<CatalogQuery, Value>) -> Binding<Value> {
        Binding { query[keyPath: path] } set: { new in list.change { $0[keyPath: path] = new } }
    }

    // MARK: - The parts

    private var look: some View {
        Section {
            ShapePicker(shape: $shape)
            if list.canGroup {
                Toggle(.Items.groupByPlace, isOn: visit.map { Bindable($0).isGrouped } ?? $isGrouped)
                    .accessibilityIdentifier("group-by-place")
            }
            if workspace.canWrite, !list.selection.isActive {
                Button(.Items.chooseSeveral, systemImage: "checkmark.circle") {
                    list.selection.begin()
                    dismiss()
                }
                .accessibilityIdentifier("select-items")
            }
            if let archive = query.archive {
                Button {
                    dismiss()
                    openArchive(archive)
                } label: {
                    HStack {
                        Label(.Items.archive, systemImage: "archivebox").foregroundStyle(Color.primary)
                        Spacer()
                        if list.catalog.archived > 0 {
                            Text(list.catalog.archived, format: .number).foregroundStyle(.brandMuted)
                        }
                        Image(systemName: "chevron.forward")
                            .font(.footnote.weight(.semibold))
                            .foregroundStyle(.brandMuted)
                            .accessibilityHidden(true)
                    }
                }
                .accessibilityIdentifier("open-archive")
            }
        }
    }

    private var subjects: some View {
        Section {
            // An order of the whole list needs the list in one piece.
            Picker(list.isInGroups ? .Items.sortInGroups : .Items.sortItems, selection: value(\.sort)) {
                ForEach(ItemOrder.allCases, id: \.self) { Text($0.label).tag($0.rawValue) }
            }
            .accessibilityIdentifier("sort")
            if start.area.isEmpty {
                NavigationLink {
                    AreaChoice(list: list, workspace: workspace)
                } label: {
                    LabeledContent { Text(verbatim: place) } label: { Text(.Items.area) }
                }
                .accessibilityIdentifier("choose-area")
            }
            if start.type.isEmpty, !workspace.itemTypes.isEmpty {
                Picker(.Items.filterType, selection: value(\.type)) {
                    anyChoice
                    ForEach(workspace.itemTypes, id: \.slug) { Text(verbatim: $0.label).tag($0.slug) }
                }
                .accessibilityIdentifier("type")
            }
            Picker(.Items.filterStatus, selection: value(\.status)) {
                anyChoice
                ForEach(ItemStatus.allCases.filter { !start.isArchive || $0 != .inUse }, id: \.self) {
                    Text($0.label).tag($0.rawValue)
                }
            }
            .accessibilityIdentifier("status")
            Picker(.Items.reportWarranty, selection: value(\.warranty)) {
                anyChoice
                ForEach(WarrantyState.allCases, id: \.self) { Text($0.label).tag($0.rawValue) }
            }
            .accessibilityIdentifier("warranty")
            if !workspace.tags.isEmpty {
                NavigationLink {
                    TagChoice(list: list, tags: workspace.tags)
                } label: {
                    LabeledContent { Text(verbatim: tags) } label: { Text(.Items.webTags) }
                }
                .accessibilityIdentifier("choose-tags")
            }
            if start.seller.isEmpty, !workspace.sellers.isEmpty {
                NavigationLink {
                    SellerChoice(list: list, sellers: workspace.sellers)
                } label: {
                    let seller = workspace.sellers.first { $0.id == query.seller }?.name
                    LabeledContent {
                        Text(verbatim: seller ?? String(localized: .Items.anySeller))
                    } label: {
                        Text(.Items.seller)
                    }
                }
                .accessibilityIdentifier("choose-seller")
            }
        }
    }

    /// Nothing is chosen.
    private var anyChoice: some View { Text(.Items.all).tag("") }

    private var tags: String {
        guard !query.tags.isEmpty else { return String(localized: .Items.all) }
        return query.tags.map(workspace.label(ofTag:)).joined(separator: ", ")
    }

    private var place: String {
        if query.isUnassigned { return String(localized: .Items.unassigned) }
        if let name = ItemLooks(workspace).places[query.area] { return name }
        return workspace.locations.first { $0.id == query.location }?.name ?? String(localized: .Items.allAreas)
    }

    @ViewBuilder private var more: some View {
        Section {
            Toggle(.Items.lentOut, isOn: value(\.isLent)).accessibilityIdentifier("lent")
        } header: {
            Text(.Items.showOnly)
        }
        if !start.isArchive {
            Section {
                Toggle(.Items.archiveAndDrafts, isOn: Binding { !query.isActiveOnly } set: { new in
                    list.change { $0.isActiveOnly = !new }
                })
                .accessibilityIdentifier("inactive")
            } header: {
                Text(.Items.showAlso)
            }
        }
    }

    private var gaps: some View {
        Section {
            ForEach(ItemGap.allCases.filter { $0 != .tags || start.tags.isEmpty }, id: \.self) { gap in
                Toggle(
                    gap.label,
                    isOn: Binding { query.missing.contains(gap) } set: { isOn in
                        list.search(query.lacking(isOn ? query.missing.union([gap]) : query.missing.subtracting([gap])))
                    }
                )
                .accessibilityIdentifier(gap.rawValue)
            }
        } header: {
            Text(.Items.missingData)
        }
    }

    // MARK: - The end

    private var count: LocalizedStringResource {
        list.total.map { .Items.showItemCount($0) } ?? .Items.applyFilters
    }
}

extension View {
    /// For a sheet with filters, which has no field, around its `safeAreaBar`. On an iPad on its side, iOS can keep the
    /// room of a keyboard that has gone, and the bar would then cover the filters.
    func withoutKeyboard() -> some View { ignoresSafeArea(.keyboard) }
}

/// The choice between rows and tiles.
struct ShapePicker: View {
    @Binding var shape: ListShape

    var body: some View {
        Picker(selection: $shape) {
            Label(.Items.viewAsList, systemImage: "list.bullet").tag(ListShape.list)
            Label(.Items.viewAsTiles, systemImage: "square.grid.2x2").tag(ListShape.tiles)
        } label: {
            Text(.Items.listView)
        }
        .pickerStyle(.segmented)
        .accessibilityIdentifier("shape")
    }
}

/// The buttons below the filters of a list.
struct FilterFooter: View {
    @Environment(\.dynamicTypeSize) private var typeSize
    /// What the list shows now.
    let text: LocalizedStringResource
    let canReset: Bool
    let reset: () -> Void
    let done: () -> Void

    var body: some View {
        let isTall = typeSize.isAccessibilitySize
        (isTall ? AnyLayout(VStackLayout(spacing: 8)) : AnyLayout(HStackLayout(spacing: 12))) {
            Button(action: reset) {
                Text(.Items.resetFilters).frame(maxWidth: isTall ? .infinity : nil).padding(.vertical, 4)
            }
            .buttonStyle(.glass)
            .disabled(!canReset)
            .accessibilityIdentifier("reset")
            Button(action: done) {
                Text(text).frame(maxWidth: .infinity).padding(.vertical, 4).contentTransition(.numericText())
            }
            .buttonStyle(.glassProminent)
            .foregroundStyle(.brandOnAccent)
            .accessibilityIdentifier("apply")
        }
        .controlSize(.large)
        .lineLimit(1)
        .minimumScaleFactor(0.7)
        .dynamicTypeSize(...DynamicTypeSize.accessibility2)
        .padding(.horizontal, 20)
        .padding(.vertical, 8)
    }
}
