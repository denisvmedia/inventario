import InventarioCore
import SwiftUI

/// Finds tags by typing, and adds the ones that are not there. The page around it has the title and the buttons.
struct TagPage<Head: View>: View {
    /// What is in the search field.
    @Binding var typed: String
    let tags: [ItemTag]
    /// The tags at the top, by their slugs. A tag that the server does not have yet is known by its text.
    let first: [String]
    let chosen: Set<String>
    /// The tags that a record loses.
    var removed: Set<String> = []
    let toggle: (String) -> Void
    let add: (String) -> Void
    @ViewBuilder let head: Head

    var body: some View {
        let text = typed.trimmingCharacters(in: .whitespacesAndNewlines)
        List {
            head.listRowBackground(Color.clear).listRowSeparator(.hidden)
            if !text.isEmpty, tags.tag(named: text, among: first) == nil {
                Button { enter(text) } label: {
                    Label { Text(verbatim: text) } icon: { Image(systemName: "plus.circle.fill") }
                }
                .listRowBackground(Color.brandSurface)
                .accessibilityLabel(Text(.Form.addTag))
                .accessibilityValue(Text(verbatim: text))
                .accessibilityIdentifier("add-tag")
            }
            ForEach(shown(with: text), id: \.self, content: row)
        }
        .contentMargins(.top, 4, for: .scrollContent)
        .scrollContentBackground(.hidden)
        .pageBackground()
        .navigationBarTitleDisplayMode(.inline)
        .searchable(
            text: Binding { typed } set: { typed = $0.cut(to: ItemTag.longestLabel) }, prompt: Text(.Form.findOrAddTag)
        )
        .onSubmit(of: .search) { if !text.isEmpty { enter(text) } }
    }

    private func row(_ tag: String) -> some View {
        let isRemoved = removed.contains(tag)
        return ChoiceRow(
            text: Text(verbatim: tags.label(of: tag)), symbol: "tag", isChosen: chosen.contains(tag),
            warning: isRemoved ? .Bulk.tagRemoved : nil
        ) {
            toggle(tag)
            typed = ""
        }
        .accessibilityIdentifier("tag-\(tag)")
    }

    private func shown(with text: String) -> [String] {
        (first + tags.map(\.slug).filter { !first.contains($0) }).filter { tags.label(of: $0).isFound(by: text) }
    }

    private func enter(_ text: String) {
        add(tags.tag(named: text, among: first) ?? text)
        typed = ""
    }
}

extension TagPage where Head == EmptyView {
    init(
        typed: Binding<String>, tags: [ItemTag], first: [String], chosen: Set<String>,
        toggle: @escaping (String) -> Void, add: @escaping (String) -> Void
    ) {
        self.init(typed: typed, tags: tags, first: first, chosen: chosen, toggle: toggle, add: add) {
            EmptyView()
        }
    }
}

extension [ItemTag] {
    /// A tag that is not in the list goes by its slug.
    func label(of tag: String) -> String { first { $0.slug == tag }?.label ?? tag }

    /// The slug of the tag with this label, or a new tag that was typed before.
    func tag(named label: String, among new: [String]) -> String? {
        first { $0.label.caseInsensitiveCompare(label) == .orderedSame }?.slug
            ?? new.first { $0.caseInsensitiveCompare(label) == .orderedSame }
    }

    /// The tag for a text that is still in the field. Nil when there is none.
    func tag(typed text: String, among new: [String]) -> String? {
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        return text.isEmpty ? nil : tag(named: text, among: new) ?? text
    }
}
