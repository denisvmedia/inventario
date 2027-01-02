import InventarioCore
import SwiftUI

struct TagsScreen: View {
    let workspace: Workspace
    @State private var forFiles = false

    init(_ workspace: Workspace) { self.workspace = workspace }

    var body: some View {
        let files = forFiles
        OrganizeList(
            workspace: workspace, title: .Settings.webTags, symbol: "tag",
            empty: .Organize.tagsEmpty, hint: .Organize.tagsEmptyHint, add: .Form.addTag
        ) { connection, inventory in
            try await connection.tags(forFiles: files, in: inventory)
        } entry: { tag, _ in
            var query = CatalogQuery()
            query.tags = [tag.slug]
            return .init(
                name: tag.label,
                detail: files ? String(localized: .Files.fileCount(tag.fileCount)) : itemCount(tag.itemCount),
                color: tag.color ?? .muted,
                query: !files && tag.itemCount > 0 ? query.text : nil, deletion: tag.deletion(files)
            )
        } editor: { tag, _ in
            TagEditor(workspace: workspace, tag: tag, files: files, color: tag?.color ?? .muted)
        }
        .id(files)
        .safeAreaInset(edge: .top) {
            Picker(.Settings.webTags, selection: $forFiles) {
                Text(.Shell.items).tag(false)
                Text(.Shell.files).tag(true)
            }
            .pickerStyle(.segmented)
            .frame(maxWidth: ReadableWidth.widest)
            .padding(.horizontal)
            .accessibilityIdentifier("tag-kind")
        }
    }
}

private extension ItemTag {
    func deletion(_ files: Bool) -> Deletion {
        Deletion(message: .Organize.deleteTagConfirmation(label, files ? fileCount : itemCount), change: .delete(self))
    }
}

private struct TagEditor: View {
    let workspace: Workspace
    let tag: ItemTag?
    let files: Bool
    @State var color: TagColor

    var body: some View {
        EntryForm(
            workspace, title: tag == nil ? .Form.addTag : .Organize.editTag, label: .Organize.tagName,
            name: tag?.label, limit: ItemTag.longestLabel, deletion: tag?.deletion(files)
        ) { name in
            .tag(tag, forFiles: files, label: name, color: color)
        } fields: { _ in
            Picker(.Organize.color, selection: $color) {
                ForEach(TagColor.allCases, id: \.self) { choice in
                    Label {
                        Text(choice.label)
                    } icon: {
                        Image(systemName: "circle.fill").foregroundStyle(choice.swatch)
                    }
                    .tag(choice)
                }
            }
        }
    }
}

extension TagColor {
    var swatch: Color {
        switch self {
        case .muted: .gray
        case .red: .red
        case .orange: .orange
        case .amber: .yellow
        case .green: .green
        case .blue: .blue
        }
    }

    var label: LocalizedStringResource {
        switch self {
        case .muted: .Organize.colorGray
        case .red: .Organize.colorRed
        case .orange: .Organize.colorOrange
        case .amber: .Organize.colorAmber
        case .green: .Organize.colorGreen
        case .blue: .Organize.colorBlue
        }
    }
}
