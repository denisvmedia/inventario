import InventarioCore
import SwiftUI

struct MakeBackupSheet: View {
    @Environment(\.dismiss) private var dismiss
    @FocusState private var focus: Bool?
    @State private var description = String(
        localized: .Backups.backupOf(Date.now.formatted(date: .abbreviated, time: .omitted))
    )
    @State private var includeFiles = true
    @State private var chosen: Set<Location.ID> = []
    @State private var submission = Submission()
    let workspace: Workspace
    let created: () -> Void

    private var locations: [Location] { workspace.locations.filter { chosen.contains($0.id) } }

    var body: some View {
        SheetPage(
            title: .Backups.makeBackup, isBusy: submission.isBusy, isEdited: true,
            error: submission.failure?.text, focus: focus
        ) {
            Section {
                FieldRow(.Backups.description, text: $description, focus: $focus, true)
                    .textInputAutocapitalization(.sentences)
                    .submitLabel(.done)
                    .accessibilityIdentifier("backup-description")
            } footer: {
                Text(.Backups.backupIntro)
            }
            Section {
                Toggle(.Backups.backupFiles, isOn: $includeFiles)
            } footer: {
                Text(.Backups.backupFilesHint)
            }
            Section {
                if let failure = workspace.placesFailure {
                    FailureRow(failure) { workspace.reload() }
                } else if !workspace.hasLoadedPlaces {
                    ProgressLine()
                }
                ChoiceRow(text: Text(.Backups.all), isChosen: chosen.isEmpty) { chosen.removeAll() }
                ForEach(workspace.locations) { location in
                    ChoiceRow(text: Text(verbatim: location.name), isChosen: chosen.contains(location.id)) {
                        if !chosen.insert(location.id).inserted { chosen.remove(location.id) }
                    }
                }
                if let failure = submission.failure { ErrorRow(failure.text) }
            } header: {
                SectionName(.Backups.backupPlaces)
            }
        } action: {
            MainButton(.Backups.create, isBusy: submission.isBusy, action: make)
                .disabled(description.isBlank || locations.count != chosen.count || !workspace.canManagePlaces)
        }
        .onChange(of: description) {
            description = description.cut(to: 500)
            submission.reset()
        }
        .onChange(of: chosen, submission.reset)
        .onChange(of: includeFiles, submission.reset)
    }

    private func make() {
        let selection = locations
        guard selection.count == chosen.count else { return }
        submission.run { [description, includeFiles] in
            try await workspace.connection.makeBackup(
                in: workspace.inventory, description: description, locations: selection, includeFiles: includeFiles
            )
        } onSuccess: {
            dismiss()
            created()
        }
    }
}

struct RestoreSheet: View {
    @Environment(\.dismiss) private var dismiss
    @State private var way = RestoreWay.add
    @State private var trial = true
    @State private var submission = Submission()
    let workspace: Workspace
    let backup: Backup
    let started: () -> Void

    var body: some View {
        SheetPage(
            title: .Backups.restore, isBusy: submission.isBusy, isEdited: way != .add || !trial,
            error: submission.failure?.text, focus: Int?.none
        ) {
            Section {
                ForEach(RestoreWay.allCases, id: \.self) { choice in
                    Button { way = choice } label: {
                        HStack {
                            VStack(alignment: .leading, spacing: 4) {
                                Text(choice.label).foregroundStyle(Color.primary)
                                Text(choice.hint).font(.note).foregroundStyle(.brandMuted)
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            if way == choice { Image(systemName: "checkmark") }
                        }
                        .contentShape(.rect)
                    }
                    .accessibilityAddTraits(way == choice ? .isSelected : [])
                }
            } header: {
                SectionName(.Backups.restoreWay)
            }
            Section {
                Toggle(.Backups.restoreCheck, isOn: $trial)
                    .accessibilityIdentifier("restore-trial")
                if let failure = submission.failure { ErrorRow(failure.text) }
            } footer: {
                Text(.Backups.restoreCheckHint)
            }
        } action: {
            MainButton(.Backups.start, isBusy: submission.isBusy, action: start)
                .disabled(!workspace.canManagePlaces)
        }
        .onChange(of: way, submission.reset)
        .onChange(of: trial, submission.reset)
    }

    private func start() {
        submission.run { [way, trial] in
            try await workspace.connection.restore(backup, in: workspace.inventory, way: way, trial: trial)
        } onSuccess: {
            dismiss()
            started()
        }
    }
}

private extension RestoreWay {
    var label: LocalizedStringResource {
        switch self {
        case .add: .Backups.restoreAdd
        case .update: .Backups.restoreUpdate
        case .replace: .Backups.restoreReplace
        }
    }

    var hint: LocalizedStringResource {
        switch self {
        case .add: .Backups.restoreAddHint
        case .update: .Backups.restoreUpdateHint
        case .replace: .Backups.restoreReplaceHint
        }
    }
}
