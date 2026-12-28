import InventarioCore
import SwiftUI

/// Changes the title, the description, the tags and the kind of a file.
struct EditFileSheet: View {
    private enum Field {
        case title, description
    }

    @Environment(\.dismiss) private var dismiss
    @FocusState private var focus: Field?
    @State private var editor: FileEditor
    @State private var isChoosingTags = false
    private let onSaved: (Bool) -> Void

    /// `onSaved` gets false when the server has kept the kind and taken everything else.
    init(
        _ file: Attachment, in workspace: Workspace, service: (any FileEditing)? = nil,
        onSaved: @escaping (Bool) -> Void
    ) {
        _editor = State(
            initialValue: FileEditor(file, in: workspace.inventory, service: service ?? workspace.connection)
        )
        self.onSaved = onSaved
    }

    var body: some View {
        SheetPage(
            title: .Files.editFile, isBusy: editor.submission.isBusy, isEdited: editor.isEdited,
            error: editor.submission.failure?.text, focus: focus
        ) {
            Section {
                fields
                if let failure = editor.submission.failure { ErrorRow(failure.text) }
            }
            .disabled(!editor.isLoaded || editor.submission.isBusy)
            if let failure = editor.failure {
                FailureRow(failure) { Task { await editor.load() } }.listRowBackground(Color.clear)
            } else if !editor.isLoaded {
                ProgressLine().listRowBackground(Color.clear)
            }
        } action: {
            MainButton(.Common.save, isBusy: editor.submission.isBusy) {
                editor.save { isWhole in
                    dismiss()
                    onSaved(isWhole)
                }
            }
            .disabled(!editor.canSave && !editor.submission.isBusy)
        }
        .task { await editor.load() }
        .onChange(of: editor.details, editor.submission.reset)
        .sheet(isPresented: $isChoosingTags) { FileTagsSheet(editor: editor) }
    }

    /// Blank for a kind that this version does not know.
    private var kind: String { editor.details.kind.map { String(localized: $0.label) } ?? "" }

    @ViewBuilder private var fields: some View {
        FieldRow(.Files.fileTitle, text: $editor.details.title, focus: $focus, .title, next: .description)
            .textInputAutocapitalization(.sentences)
            .accessibilityIdentifier("file-title")
        LongFieldRow(
            .Shell.description, text: $editor.details.description, lines: 2, focus: $focus, .description
        )
        .textInputAutocapitalization(.sentences)
        .accessibilityIdentifier("file-description")
        PickRow(name: String(localized: .Items.webTags), value: editor.tagNames, symbol: "tag") {
            isChoosingTags = true
        }
        .accessibilityIdentifier("file-tags")
        Menu {
            Picker(.Files.fileCategory, selection: $editor.details.kind) {
                ForEach(FileKind.allCases, id: \.self) { Text($0.label).tag(FileKind?.some($0)) }
            }
        } label: {
            PickLabel(name: String(localized: .Files.fileCategory), value: kind)
        }
        .buttonStyle(.plain)
        .listRowBackground(Color.brandSurface)
        .accessibilityLabel(Text(.Files.fileCategory))
        .accessibilityValue(Text(verbatim: kind))
        .accessibilityIdentifier("file-kind")
    }
}

/// The tags of one file. A tap chooses one or takes it away.
private struct FileTagsSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var typed = ""
    let editor: FileEditor

    var body: some View {
        let chosen = editor.details.tags
        NavigationStack {
            TagPage(
                typed: $typed, tags: editor.tags, first: chosen, chosen: Set(chosen), toggle: editor.toggle,
                add: editor.add
            )
            .navigationTitle(Text(.Items.webTags))
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    // What was typed belongs to the choice.
                    Button(role: .confirm) {
                        if let tag = editor.tags.tag(typed: typed, among: chosen) { editor.add(tag) }
                        dismiss()
                    }
                    .accessibilityIdentifier("close-choice")
                }
            }
        }
        .presentationDetents(typeSize.isAccessibilitySize ? [.large] : [.medium, .large])
    }
}

extension FileKind {
    var label: LocalizedStringResource {
        switch self {
        case .images: .Files.photoFiles
        case .documents: .Files.documentFiles
        case .other: .Files.otherKind
        }
    }
}
