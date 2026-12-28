import InventarioCore
import SwiftUI

/// The entries of the menu of a file. A test finds one by its title, because the system drops the identifier of an
/// entry in a section.
struct FileMenu: View {
    let file: Attachment
    let groups: [[FileAction]]
    let act: (FileAction) -> Void

    var body: some View {
        ForEach(groups, id: \.self) { group in
            Section { ForEach(group, id: \.self, content: entry) }
        }
    }

    @ViewBuilder private func entry(_ action: FileAction) -> some View {
        switch action {
        case .open(let owner):
            Button(.Viewer.openNamed(owner.entityName), systemImage: owner.symbol) { act(action) }
        case .scan:
            Button { act(action) } label: {
                Label(.Files.scanFileForItems, systemImage: "sparkles")
                Text(.Files.scanFileHint)
            }
        case .edit:
            Button { act(action) } label: {
                Label(.Files.editFile, systemImage: "pencil")
                Text(.Files.editFileHint)
            }
        case .attach:
            Button(.Files.addToItem, systemImage: "link") { act(action) }
        case .select:
            Button(.Items.chooseSeveral, systemImage: "checkmark.circle") { act(action) }
        case .unlink:
            Button(.Viewer.unlinkFile, systemImage: "minus.circle", role: .destructive) { act(action) }
        case .trash:
            Button(
                file.isBackup ? .Files.deleteForever : .Items.moveToTrash, systemImage: "trash", role: .destructive
            ) {
                act(action)
            }
        }
    }
}

/// Opens the menu of a file at a long press, together with a preview. Without an entry there is no menu.
struct HeldFile: ViewModifier {
    @Environment(\.files) private var cache
    let file: Attachment
    let groups: [[FileAction]]
    let act: (FileAction) -> Void

    func body(content: Content) -> some View {
        content.contextMenu {
            FileMenu(file: file, groups: groups, act: act)
        } preview: {
            FilePreview(file: file, cache: cache)
        }
    }
}

/// The button that opens the menu of a file. While the file changes, it shows that.
struct FileMenuButton<Label: View>: View {
    let file: Attachment
    let groups: [[FileAction]]
    let isBusy: Bool
    let act: (FileAction) -> Void
    @ViewBuilder let label: Label

    var body: some View {
        Menu {
            FileMenu(file: file, groups: groups, act: act)
        } label: {
            label.opacity(isBusy ? 0 : 1).overlay { if isBusy { ProgressView() } }
        }
        // The system would turn the order around in a menu that opens upward.
        .menuOrder(.fixed)
        .buttonStyle(.plain)
        .disabled(isBusy)
        .accessibilityLabel(Text(.Viewer.attachmentActions))
        .accessibilityValue(Text(verbatim: file.title))
        .accessibilityIdentifier("file-menu")
    }
}

/// Shows the questions and the forms that belong to the menu of a file.
struct FileActsLayer: ViewModifier {
    @Environment(\.open) private var open
    @Environment(Banners.self) private var banners: Banners?
    @Bindable var acts: FileActs
    let workspace: Workspace

    func body(content: Content) -> some View {
        content
            .alert(
                Text(acts.question?.title ?? .Items.moveToTrash),
                isPresented: Binding { acts.question != nil } set: { if !$0 { acts.question = nil } },
                presenting: acts.question
            ) { question in
                Button(question.button, role: question.subject == .scan ? nil : .destructive) {
                    acts.agree(to: question, banners: banners) { open($0) }
                }
                .accessibilityIdentifier("confirm")
                Button(.Common.cancel, role: .cancel) {}
            } message: { question in
                Text(question.text)
            }
            .sheet(item: $acts.form) { form in
                switch form {
                case .edit(let file):
                    EditFileSheet(file, in: workspace) { isWhole in
                        banners?.show(isWhole ? .Account.changesSaved : .Files.categoryNotSaved)
                        workspace.reload()
                    }
                case .item(let file):
                    ItemPicker(workspace: workspace, excluded: file.items) { item in
                        if let item { acts.attach(file, to: item.id, banners: banners) }
                    }
                }
            }
    }
}

extension Attachment {
    /// The items that have it already.
    fileprivate var items: Set<Item.ID> { Set(links.filter { $0.entityType == "commodity" }.map(\.entityId)) }
}

extension FileQuestion {
    var title: LocalizedStringResource {
        switch subject {
        case .scan: .Files.scanFileForItems
        case .unlink: .Viewer.unlinkFile
        case .trash: file.isBackup ? .Files.deleteForever : .Items.moveToTrash
        }
    }

    var button: LocalizedStringResource { subject == .scan ? .Files.scan : title }

    var text: LocalizedStringResource {
        switch subject {
        case .scan: .Files.scanFileConfirmation(file.title)
        case .unlink: .Places.unlinkPlaceFileConfirmation
        case .trash where file.isBackup: .Files.deleteBackupFileConfirmation(file.title)
        case .trash: .Files.trashFileConfirmation(file.title)
        }
    }
}
