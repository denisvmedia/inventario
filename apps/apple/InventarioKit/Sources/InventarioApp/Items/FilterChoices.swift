import InventarioCore
import SwiftUI

/// Any place, none, a whole location or one area.
struct AreaChoice: View {
    @Environment(\.dismiss) private var dismiss
    let list: ItemList
    let workspace: Workspace

    var body: some View {
        ChoicePage(title: .Items.area, count: workspace.areas.count + workspace.locations.count) { text in
            if text.isEmpty {
                Section {
                    row(Text(.Items.allAreas), isChosen: !hasPlace) { _ in }
                    if list.start.location.isEmpty {
                        row(Text(.Items.unassigned), isChosen: query.isUnassigned) { $0.isUnassigned = true }
                    }
                }
            }
            ForEach(locations) { location in
                let isWhole = list.start.location.isEmpty && workspace.hasSeveralLocations
                    && location.name.isFound(by: text)
                let areas = workspace.areas.filter {
                    $0.location == location.id && ($0.name.isFound(by: text) || location.name.isFound(by: text))
                }
                if isWhole || !areas.isEmpty {
                    Section {
                        if isWhole {
                            row(Text(.Items.wholePlace(location.name)), isChosen: query.location == location.id) {
                                $0.location = location.id
                            }
                        }
                        ForEach(areas) { area in
                            row(Text(verbatim: area.name), isChosen: query.area == area.id) { $0.area = area.id }
                        }
                    } header: {
                        if workspace.hasSeveralLocations { Text(verbatim: location.name) }
                    }
                }
            }
        }
    }

    private var query: CatalogQuery { list.query }
    private var hasPlace: Bool {
        !query.area.isEmpty || query.isUnassigned || !query.location.isEmpty && list.start.location.isEmpty
    }

    private var locations: [Location] {
        workspace.locations.filter { list.start.location.isEmpty || $0.id == list.start.location }
    }

    /// The server refuses a location together with items that have no place, so one choice takes the others away.
    private func row(
        _ text: Text, isChosen: Bool, _ choose: @escaping (inout CatalogQuery) -> Void
    ) -> some View {
        ChoiceRow(text: text, isChosen: isChosen) {
            list.change {
                $0.area = ""
                $0.location = ""
                $0.isUnassigned = false
                choose(&$0)
            }
            dismiss()
        }
    }
}

struct SellerChoice: View {
    @Environment(\.dismiss) private var dismiss
    let list: ItemList
    let sellers: [Seller]

    var body: some View {
        ChoicePage(title: .Items.seller, count: sellers.count) { text in
            if text.isEmpty { row(Text(.Items.anySeller), "") }
            ForEach(sellers.filter { $0.name.isFound(by: text) }) { row(Text(verbatim: $0.name), $0.id) }
        }
    }

    private func row(_ text: Text, _ id: String) -> some View {
        ChoiceRow(text: text, isChosen: list.query.seller == id) {
            list.change { $0.seller = id }
            dismiss()
        }
    }
}

/// Any number of tags. An item has to have all of them.
struct TagChoice: View {
    let list: ItemList
    let tags: [ItemTag]

    var body: some View {
        ChoicePage(title: .Items.webTags, count: tags.count) { text in
            ForEach(tags.filter { $0.label.isFound(by: text) && !list.start.tags.contains($0.slug) }) { tag in
                let isChosen = list.query.tags.contains(tag.slug)
                ChoiceRow(text: Text(verbatim: tag.label), isChosen: isChosen) {
                    let others = list.query.tags.filter { $0 != tag.slug }
                    list.search(list.query.tagged(isChosen ? others : others + [tag.slug]))
                }
            }
        }
    }
}
