import InventarioCore
import SwiftUI

/// The sheets over a form. The model knows which one is open, so it is there again after a restart.
struct FormSheets: ViewModifier {
    @Bindable var model: FormModel
    @Bindable var attaching: Attaching

    func body(content: Content) -> some View {
        content
            .sheet(item: $model.view.sheet) { sheet in
                switch sheet {
                case .type: TypeSheet(model: model)
                case .area: AreaSheet(model: model)
                case .tags: TagSheet(model: model)
                case .seller: SellerSheet(model: model)
                case .link(let field):
                    ItemPicker(workspace: model.workspace, offersNone: true, excluded: own) { item in
                        model.change { $0.custom[field] = .value(item.map { .text($0.id) } ?? .null) }
                    }
                }
            }
            .sheet(isPresented: $attaching.isChoosingExisting) {
                ExistingFilePicker(
                    target: model.fileTarget, workspace: model.workspace,
                    taken: Set((model.form?.files ?? []).compactMap(\.attachment?.id)), choose: model.add
                )
            }
    }

    /// An item cannot lead to itself.
    private var own: Set<Item.ID> { if case .item(let id) = model.subject { [id] } else { [] } }
}

extension FormView.Sheet: Identifiable {
    public var id: Self { self }
}

extension FormModel {
    /// Where the files of the form go.
    var fileTarget: UploadTarget {
        switch subject {
        case .new: workspace.target(nil)
        case .item(let id): workspace.target(id)
        case .draft(let id): workspace.target(id, .draft)
        }
    }
}

/// A list of choices that opens at half the height of the screen, in reach of the thumb. A tap chooses and closes.
private struct ChoiceSheet<Rows: View>: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var typeSize
    let title: LocalizedStringResource
    let count: Int
    @ViewBuilder let rows: (String) -> Rows

    var body: some View {
        NavigationStack {
            ChoicePage(title: title, count: count, rows: rows)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button(role: .close) { dismiss() }.accessibilityIdentifier("close-choice")
                    }
                }
        }
        .presentationDetents(typeSize.isAccessibilitySize || count > 12 ? [.large] : [.medium, .large])
    }
}

private struct TypeSheet: View {
    @Environment(\.dismiss) private var dismiss
    let model: FormModel

    var body: some View {
        let types = model.context.types
        ChoiceSheet(title: .Items.filterType, count: types.count) { text in
            ForEach(types.filter { $0.label.isFound(by: text) }, id: \.slug) { type in
                ChoiceRow(
                    text: Text(verbatim: type.label), symbol: type.symbol,
                    isChosen: type.slug == model.form?.values.type
                ) {
                    model.choose(type: type.slug)
                    dismiss()
                }
                .accessibilityIdentifier("type-\(type.slug)")
            }
        }
    }
}

/// The areas of each location.
private struct AreaSheet: View {
    @Environment(\.dismiss) private var dismiss
    let model: FormModel

    var body: some View {
        let workspace = model.workspace
        ChoiceSheet(title: .Items.area, count: workspace.areas.count) { text in
            if text.isEmpty { Section { row(Text(.Items.unassigned), "", symbol: "square.dashed") } }
            ForEach(workspace.locations) { location in
                let areas = workspace.areas.filter {
                    $0.location == location.id && ($0.name.isFound(by: text) || location.name.isFound(by: text))
                }
                if !areas.isEmpty {
                    Section {
                        ForEach(areas) { row(Text(verbatim: $0.name), $0.id, symbol: "mappin.and.ellipse") }
                    } header: {
                        if workspace.hasSeveralLocations { Text(verbatim: location.name) }
                    }
                }
            }
            if let failure = workspace.placesFailure {
                FailureRow(failure) { Task { await workspace.loadLists() } }.listRowBackground(Color.brandSurface)
            }
        }
    }

    private func row(_ text: Text, _ id: Area.ID, symbol: String) -> some View {
        ChoiceRow(text: text, symbol: symbol, isChosen: model.form?.values.area == id) {
            model.change { $0.area = id }
            dismiss()
        }
        .accessibilityIdentifier("area-\(id)")
    }
}

/// Finds tags by typing, and adds the ones that are not there. A tap chooses or takes away.
private struct TagSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var typeSize
    @Bindable var model: FormModel

    /// The most code points that the server takes.
    private static let longest = 64

    var body: some View {
        let typed = model.view.tag.trimmingCharacters(in: .whitespacesAndNewlines)
        NavigationStack {
            List {
                if !typed.isEmpty, tag(named: typed) == nil {
                    Button { enter(typed) } label: {
                        Label { Text(verbatim: typed) } icon: { Image(systemName: "plus.circle.fill") }
                    }
                    .listRowBackground(Color.brandSurface)
                    .accessibilityLabel(Text(.Form.addTag))
                    .accessibilityValue(Text(verbatim: typed))
                    .accessibilityIdentifier("add-tag")
                }
                ForEach(tags(with: typed), id: \.self) { slug in
                    ChoiceRow(
                        text: Text(verbatim: model.workspace.label(ofTag: slug)), symbol: "tag",
                        isChosen: chosen.contains(slug)
                    ) {
                        toggle(slug)
                    }
                    .accessibilityIdentifier("tag-\(slug)")
                }
            }
            .contentMargins(.top, 4, for: .scrollContent)
            .scrollContentBackground(.hidden)
            .background(Color.brandBackground, ignoresSafeAreaEdges: .all)
            .navigationTitle(Text(.Items.webTags))
            .navigationBarTitleDisplayMode(.inline)
            .searchable(text: search, prompt: Text(.Form.findOrAddTag))
            .onSubmit(of: .search) { if !typed.isEmpty { enter(typed) } }
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    // What was typed belongs to the choice.
                    Button(role: .confirm) {
                        if !typed.isEmpty { enter(typed) }
                        dismiss()
                    }
                    .accessibilityIdentifier("close-choice")
                }
            }
        }
        .presentationDetents(typeSize.isAccessibilitySize ? [.large] : [.medium, .large])
    }

    private var search: Binding<String> {
        Binding { model.view.tag } set: { model.view.tag = $0.cut(to: Self.longest) }
    }

    private var chosen: [String] { model.form?.values.tags ?? [] }

    /// The chosen ones come first, also those that the server does not have yet.
    private func tags(with typed: String) -> [String] {
        let others = model.workspace.tags.map(\.slug).filter { !chosen.contains($0) }
        return (chosen + others).filter { model.workspace.label(ofTag: $0).isFound(by: typed) }
    }

    /// The slug of the tag with this label, or a new tag that was typed before.
    private func tag(named label: String) -> String? {
        model.workspace.tags.first { $0.label.caseInsensitiveCompare(label) == .orderedSame }?.slug
            ?? chosen.first { $0.caseInsensitiveCompare(label) == .orderedSame }
    }

    private func enter(_ label: String) {
        let tag = tag(named: label) ?? label
        if !chosen.contains(tag) { model.change { $0.tags.append(tag) } }
        model.view.tag = ""
    }

    private func toggle(_ tag: String) {
        model.change { values in
            if values.tags.contains(tag) { values.tags.removeAll { $0 == tag } } else { values.tags.append(tag) }
        }
        model.view.tag = ""
    }
}
