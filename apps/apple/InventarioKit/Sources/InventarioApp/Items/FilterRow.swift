import InventarioCore
import SwiftUI

/// The names of what a query is about.
extension Workspace {
    /// What a list was opened for, or nil for the list of everything.
    func name(of start: CatalogQuery) -> String? {
        let name = subject(of: start)
        guard start.isArchive else { return name }
        return String(localized: name.map { .Items.archiveOf($0) } ?? .Items.archive)
    }

    private func subject(of start: CatalogQuery) -> String? {
        areas.first { $0.id == start.area }?.name ?? locations.first { $0.id == start.location }?.name
            ?? itemTypes.first { $0.slug == start.type }?.label ?? sellers.first { $0.id == start.seller }?.name
            ?? start.tags.first.map(label(ofTag:))
    }

    /// A tag that the app does not know goes by its slug.
    func label(ofTag slug: String) -> String { tags.label(of: slug) }
}

/// A condition that the person can take away, or a quick one that they can set.
struct FilterChip: Identifiable {
    let id: String
    let text: String
    let isOn: Bool
    /// The query after a tap.
    let next: CatalogQuery
}

extension ItemList {
    /// The chosen conditions, without the ones that the list was opened for.
    func chosen(in workspace: Workspace) -> [FilterChip] {
        subjects(in: workspace) + states
    }

    private func off(_ id: String, _ text: String, _ change: (inout CatalogQuery) -> Void) -> FilterChip {
        var next = query
        change(&next)
        return FilterChip(id: id, text: text, isOn: true, next: next)
    }

    /// Where the items are and what they are.
    private func subjects(in workspace: Workspace) -> [FilterChip] {
        var chips: [FilterChip] = []
        let place = String(localized: .Items.area)
        if !query.area.isEmpty, start.area.isEmpty {
            let name = workspace.areas.first { $0.id == query.area }?.name
            chips.append(off("area", name ?? place) { $0.area = "" })
        }
        if !query.location.isEmpty, start.location.isEmpty {
            let name = workspace.locations.first { $0.id == query.location }?.name
            chips.append(off("location", name ?? place) { $0.location = "" })
        }
        if !query.type.isEmpty, start.type.isEmpty {
            let name = workspace.itemTypes.first { $0.slug == query.type }?.label
            chips.append(off("type", name ?? query.type) { $0.type = "" })
        }
        if !query.seller.isEmpty, start.seller.isEmpty {
            let name = workspace.sellers.first { $0.id == query.seller }?.name
            chips.append(off("seller", name ?? String(localized: .Items.seller)) { $0.seller = "" })
        }
        return chips + query.tags.filter { !start.tags.contains($0) }.map { tag in
            off("tag-\(tag)", workspace.label(ofTag: tag)) { $0.tags.removeAll { $0 == tag } }
        }
    }

    /// What is missing or has happened to them, and what the app has no control for.
    private var states: [FilterChip] {
        var chips = ItemGap.allCases.filter(query.missing.contains).map { gap in
            off(gap.rawValue, String(localized: gap.label)) { $0.missing.remove(gap) }
        }
        if query.isArchive, !start.isArchive {
            chips.append(off("archive", String(localized: .Items.archive)) { $0.isArchive = false })
        }
        if !query.isActiveOnly {
            chips.append(off("inactive", String(localized: .Items.withArchive)) { $0.isActiveOnly = true })
        }
        if !query.other.isEmpty {
            let text = String(localized: .Items.otherConditions(query.other.count))
            chips.append(off("other", text) { $0.other = [] })
        }
        if !query.status.isEmpty {
            let text = ItemStatus(rawValue: query.status).map { String(localized: $0.label) }
            chips.append(off("status", text ?? query.status) { $0.status = "" })
        }
        // An expiring warranty has a quick filter.
        if !query.warranty.isEmpty, query.warranty != WarrantyState.expiring.rawValue {
            let text = WarrantyState(rawValue: query.warranty).map { String(localized: $0.label) }
            chips.append(off("warranty", text ?? query.warranty) { $0.warranty = "" })
        }
        return chips
    }

    /// The conditions that are one tap away.
    var quick: [FilterChip] {
        let expiring = WarrantyState.expiring.rawValue
        var chips = [
            chip("lent", .Items.lentOut, query.isLent) { $0.isLent.toggle() },
            chip("expiring", .Items.warrantyExpiring, query.warranty == expiring) {
                $0.warranty = $0.warranty == expiring ? "" : expiring
            }
        ]
        if start.area.isEmpty, start.location.isEmpty {
            chips.append(
                chip("unassigned", .Items.unassigned, query.isUnassigned) {
                    $0.isUnassigned.toggle()
                    $0.area = ""
                    $0.location = ""
                }
            )
        }
        return chips
    }

    private func chip(
        _ id: String, _ text: LocalizedStringResource, _ isOn: Bool, _ change: (inout CatalogQuery) -> Void
    ) -> FilterChip {
        var next = query
        change(&next)
        return FilterChip(id: id, text: String(localized: text), isOn: isOn, next: next)
    }
}

/// The conditions of a list and the quick filters, in a row that moves to the side. The filters that are on come first.
struct FilterRow: View {
    @Environment(\.open) private var open
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var isSaving = false
    let list: ItemList
    let workspace: Workspace

    var body: some View {
        let quick = list.quick
        HStack(spacing: 0) {
            ScrollView(.horizontal) {
                HStack(spacing: 8) {
                    ForEach(list.chosen(in: workspace) + quick.filter(\.isOn), content: chip)
                    if hasViews { views }
                    ForEach(quick.filter { !$0.isOn }, content: chip)
                }
                .padding(.leading, BarSize.margin)
                .padding(.trailing, list.isFiltered ? 8 : BarSize.margin)
            }
            .scrollIndicators(.hidden)
            .mask {
                // The chips fade out before the button instead of being cut.
                HStack(spacing: 0) {
                    Color.black
                    if list.isFiltered {
                        LinearGradient(colors: [.black, .clear], startPoint: .leading, endPoint: .trailing)
                            .frame(width: 16)
                    }
                }
            }
            if list.isFiltered {
                Button(.Items.resetFilters) { list.search(list.query.withoutFilters(list.start)) }
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.tint)
                    .frame(minHeight: BarSize.button)
                    .contentShape(.rect)
                    .padding(.leading, 4)
                    .padding(.trailing, BarSize.margin)
                    .fixedSize()
                    .accessibilityIdentifier("reset-filters")
            }
        }
        .buttonStyle(.plain)
        .modifier(ChipRowHeight())
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("filter-row")
    }

    private func chip(_ chip: FilterChip) -> some View {
        Button {
            list.search(chip.next)
        } label: {
            ChipLabel(text: chip.text, isOn: chip.isOn) {
                if chip.isOn { Image(systemName: "xmark").font(.caption.weight(.bold)) }
            }
        }
        .accessibilityLabel(Text(verbatim: chip.text))
        .accessibilityHint(chip.isOn ? Text(.Items.removeFilter) : Text(verbatim: ""))
        .accessibilityAddTraits(chip.isOn ? .isSelected : [])
        .accessibilityIdentifier("filter-\(chip.id)")
    }

    // MARK: - The saved views

    private var hasViews: Bool {
        if workspace.savedViews.isEmpty { return workspace.canWrite && list.isFiltered }
        return list.isFiltered || list.start == CatalogQuery()
    }

    /// The view that asks for what the list shows now.
    private var current: SavedView? {
        guard list.isFiltered else { return nil }
        return workspace.savedViews.first { CatalogQuery(text: $0.query) == list.query }
    }

    private var views: some View {
        let current = current
        return Menu {
            ForEach(workspace.savedViews) { view in
                let query = CatalogQuery(text: view.query)
                Button {
                    list.search(query)
                } label: {
                    Label {
                        Text(verbatim: view.name)
                    } icon: {
                        Image(systemName: view.id == current?.id ? "checkmark" : "bookmark")
                    }
                }
                .disabled(view.isBroken || !query.fits(list.start))
            }
            Section {
                if workspace.canWrite, list.isFiltered, current == nil {
                    Button(.Items.saveView, systemImage: "plus") { isSaving = true }
                }
                if !workspace.savedViews.isEmpty {
                    Button(.Items.manageViews, systemImage: "gearshape") { open(.savedViews) }
                }
            }
        } label: {
            ChipLabel(text: current?.name ?? String(localized: .Items.views), isOn: current != nil) {
                Image(systemName: "chevron.down").font(.caption.weight(.semibold))
            } leading: {
                // Keep the menu arrow but give the name the space of the decorative icon at large sizes.
                if !typeSize.isAccessibilitySize {
                    Image(systemName: "bookmark").font(.caption.weight(.semibold))
                }
            }
        }
        .accessibilityLabel(Text(verbatim: current?.name ?? String(localized: .Items.views)))
        .accessibilityAddTraits(current == nil ? [] : .isSelected)
        .accessibilityIdentifier("views")
        .sheet(isPresented: $isSaving) {
            ViewForm(workspace, query: list.query.text)
        }
    }
}

/// The look of a chip in the row below the search field.
struct ChipLabel<Leading: View, Trailing: View>: View {
    // The row scrolls horizontally. Scale the cap on long user names with
    // the label so even the built-in filters still fit at large text sizes.
    @ScaledMetric(relativeTo: .subheadline) private var maximumWidth: CGFloat = 260
    let text: String
    let isOn: Bool
    @ViewBuilder let trailing: Trailing
    @ViewBuilder let leading: Leading

    init(
        text: String, isOn: Bool, @ViewBuilder trailing: () -> Trailing,
        @ViewBuilder leading: () -> Leading = { EmptyView() }
    ) {
        self.text = text
        self.isOn = isOn
        self.trailing = trailing()
        self.leading = leading()
    }

    var body: some View {
        HStack(spacing: 6) {
            leading
            Text(verbatim: text).font(.subheadline.weight(.medium)).lineLimit(1)
            trailing
        }
        .foregroundStyle(isOn ? .brandOnAccent : .primary)
        .padding(.horizontal, 13)
        .frame(maxWidth: maximumWidth)
        .fixedSize()
        .padding(.vertical, 4)
        .frame(minHeight: 34)
        .background(isOn ? Color.accentColor : Color.brandSurface, in: .capsule)
        .frame(minHeight: BarSize.button)
        .contentShape(.rect)
    }
}
