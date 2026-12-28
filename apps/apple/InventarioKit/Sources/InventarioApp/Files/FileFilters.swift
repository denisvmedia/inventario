import InventarioCore
import SwiftUI

/// The kinds of files, and the way to the tags, in a row that moves to the side.
///
/// The row above the files and the one that stays in sight are two views, and only one of them is there. The second one
/// begins where the first one was, so that a chip stays under the finger.
struct FileFilterRow: View {
    /// Where the chips are in the row, and how much of the row is in sight. No view reads it.
    private final class Room {
        var chips: [String: CGRect] = [:]
        var width: CGFloat = 0
    }

    @State private var position: ScrollPosition
    @State private var room = Room()
    private let list: FileList
    private let chooseTags: () -> Void

    init(list: FileList, chooseTags: @escaping () -> Void) {
        self.list = list
        self.chooseTags = chooseTags
        _position = State(initialValue: ScrollPosition(x: list.chipOffset))
    }

    var body: some View {
        ScrollView(.horizontal) {
            HStack(spacing: 8) {
                if !list.tags.isEmpty || !list.query.tags.isEmpty { tags }
                kind(nil)
                ForEach(FileKind.allCases, id: \.self, content: kind)
            }
            .padding(.horizontal, BarSize.margin)
            .coordinateSpace(.named("chips"))
        }
        .scrollIndicators(.hidden)
        .scrollPosition($position)
        .onScrollGeometryChange(for: CGFloat.self, of: \.contentOffset.x) { list.chipOffset = $1 }
        .onGeometryChange(for: CGFloat.self, of: \.size.width) { room.width = $0 }
        .onAppear { showChosen() }
        .onChange(of: list.query) { showChosen() }
        .buttonStyle(.plain)
        .dynamicTypeSize(...DynamicTypeSize.accessibility1)
        .frame(height: BarSize.chips)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("filter-row")
    }

    /// Moves the chosen kind into sight, but no further than needed. The task waits until the chips have their places.
    private func showChosen() {
        Task {
            guard let chip = room.chips[Self.id(list.query.kind)] else { return }
            let last = chip.maxX + BarSize.margin - room.width
            // Without a filter the way to the tags is in sight again.
            let first = list.isFiltered ? chip.minX - BarSize.margin : 0
            let next = max(min(max(list.chipOffset, last), first), 0)
            if next != list.chipOffset { withAnimation { position.scrollTo(x: next) } }
        }
    }

    private static func id(_ kind: FileKind?) -> String { "kind-\(kind?.rawValue ?? "all")" }

    private func kind(_ kind: FileKind?) -> some View {
        let isOn = list.query.kind == kind
        return Button {
            list.change { $0.kind = kind }
        } label: {
            ChipLabel(text: String(localized: kind?.label ?? .Files.allFiles), isOn: isOn) {}
        }
        .onGeometryChange(for: CGRect.self) {
            $0.frame(in: .named("chips"))
        } action: {
            room.chips[Self.id(kind)] = $0
        }
        .accessibilityAddTraits(isOn ? .isSelected : [])
        .accessibilityIdentifier(Self.id(kind))
    }

    private var tags: some View {
        Button(action: chooseTags) {
            ChipLabel(text: list.tagText, isOn: !list.query.tags.isEmpty) {
                Image(systemName: "chevron.down").font(.caption.weight(.semibold))
            } leading: {
                Image(systemName: "tag").font(.caption.weight(.semibold))
            }
        }
        .accessibilityAddTraits(list.query.tags.isEmpty ? [] : .isSelected)
        .accessibilityIdentifier("filter-tags")
    }
}

extension FileList {
    /// Names the chosen tag, or says how many there are.
    var tagText: String {
        guard let first = query.tags.first else { return String(localized: .Items.webTags) }
        return query.tags.count == 1 ? tags.label(of: first) : String(localized: .Files.tagsChosen(query.tags.count))
    }
}

/// The form of the list and its filters. Each choice applies at once, as in the filters of the items.
struct FileFilterSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(VisitSettings.self) private var visit: VisitSettings?
    @AppStorage(ListShape.keyOfFiles) private var shape = ListShape.tiles
    let list: FileList

    var body: some View {
        NavigationStack {
            Form {
                Group {
                    Section { ShapePicker(shape: visit.map { Bindable($0).files } ?? $shape) }
                    Section {
                        Picker(
                            .Files.fileCategory,
                            selection: Binding { list.query.kind } set: { kind in list.change { $0.kind = kind } }
                        ) {
                            Text(.Files.allFiles).tag(FileKind?.none)
                            ForEach(FileKind.allCases, id: \.self) { Text($0.label).tag(FileKind?.some($0)) }
                        }
                        .accessibilityIdentifier("kind")
                        if !list.tags.isEmpty || !list.query.tags.isEmpty {
                            NavigationLink {
                                FileTagChoice(list: list)
                            } label: {
                                LabeledContent { Text(verbatim: tags) } label: { Text(.Items.webTags) }
                            }
                            .accessibilityIdentifier("choose-tags")
                        }
                    }
                }
                .listRowBackground(Color.brandSurface)
            }
            .listSectionSpacing(.compact)
            .contentMargins(.top, 4, for: .scrollContent)
            .scrollEdgeEffectStyle(.hard, for: .bottom)
            .scrollContentBackground(.hidden)
            .pageBackground()
            .navigationTitle(Text(.Shell.filters))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(role: .close) { dismiss() }.accessibilityIdentifier("close")
                }
            }
            .safeAreaBar(edge: .bottom) {
                FilterFooter(text: .Items.applyFilters, canReset: list.isFiltered) {
                    list.search(list.query.withoutFilters)
                } done: {
                    dismiss()
                }
            }
            .withoutKeyboard()
        }
        .presentationDetents(typeSize.isAccessibilitySize ? [.large] : [.medium, .large])
    }

    private var tags: String {
        guard !list.query.tags.isEmpty else { return String(localized: .Items.all) }
        return list.query.tags.map(list.tags.label).sorted().joined(separator: ", ")
    }
}

/// Any number of tags. A file has to have all of them.
private struct FileTagChoice: View {
    let list: FileList

    var body: some View {
        let known = Set(list.tags.map(\.slug))
        // A chosen tag that is gone has to stay here, or nobody could take it away.
        let tags = list.query.tags.subtracting(known).sorted() + list.tags.map(\.slug)
        ChoicePage(title: .Items.webTags, count: tags.count) { text in
            ForEach(tags.filter { list.tags.label(of: $0).isFound(by: text) }, id: \.self) { tag in
                ChoiceRow(
                    text: Text(verbatim: list.tags.label(of: tag)), symbol: "tag",
                    isChosen: list.query.tags.contains(tag)
                ) {
                    list.change { if $0.tags.remove(tag) == nil { $0.tags.insert(tag) } }
                }
                .accessibilityIdentifier("tag-\(tag)")
            }
        }
    }
}

/// The tags in a sheet of their own.
struct FileTagSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var typeSize
    let list: FileList

    var body: some View {
        NavigationStack {
            FileTagChoice(list: list)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button(role: .close) { dismiss() }.accessibilityIdentifier("close-choice")
                    }
                    if !list.query.tags.isEmpty {
                        ToolbarItem(placement: .topBarTrailing) {
                            Button(.Items.resetFilters) {
                                list.change { $0.tags = [] }
                                dismiss()
                            }
                            .accessibilityIdentifier("reset-tags")
                        }
                    }
                }
        }
        .presentationDetents(typeSize.isAccessibilitySize || list.tags.count > 12 ? [.large] : [.medium, .large])
    }
}
