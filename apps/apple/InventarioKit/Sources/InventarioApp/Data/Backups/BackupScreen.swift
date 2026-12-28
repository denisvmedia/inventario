import InventarioCore
import SwiftUI

/// The history and the archive refresh together. A restore can finish before the first poll.
struct BackupScreen: View {
    @Environment(\.close) private var close
    @State private var loader: PageLoader<BackupDetails>
    @State private var restoring = false
    @State private var started = false
    @State private var deleting = false
    @State private var submission = Submission()
    private let workspace: Workspace
    private let id: String

    init(_ workspace: Workspace, id: String) {
        self.workspace = workspace
        self.id = id
        _loader = State(initialValue: PageLoader {
            try await workspace.connection.backup(id, in: workspace.inventory)
        })
    }

    private var waiting: Bool { loader.value?.isWorking == true && loader.failure == nil }

    var body: some View {
        AccountPage(title: .Backups.backup, workspace: workspace, loader: loader) { details in
            let backup = details.backup
            Section {
                VStack(alignment: .leading, spacing: 6) {
                    Text(verbatim: backup.title).font(.headline)
                    BackupStatus(state: backup.state, time: backup.time, error: backup.error)
                }
                if backup.state == .done, workspace.canManagePlaces {
                    BackupDownloadButton(workspace: workspace, backup: backup)
                    Button(.Backups.restoreItem, systemImage: "arrow.counterclockwise") { restoring = true }
                        .disabled(details.restoring || started || loader.failure != nil)
                        .accessibilityIdentifier("restore-backup")
                }
            }
            if !details.history.isEmpty {
                Section {
                    ForEach(details.history) { record in
                        VStack(alignment: .leading, spacing: 4) {
                            Text(record.trial ? .Backups.restoreCheck : .Backups.restore)
                            BackupStatus(state: record.state, time: record.time, error: record.error)
                            if record.state == .done {
                                Text(.Backups.restoreCounts(record.items, record.errors))
                                    .font(.note)
                            }
                        }
                        .accessibilityElement(children: .combine)
                        .accessibilityIdentifier(record.state == .done ? "restore-result" : "restore-job")
                    }
                } header: {
                    SectionName(.Backups.restores)
                }
            }
            Section {
                LabeledContent(.Backups.backupPlaces, value: backup.locations.formatted())
                LabeledContent(.Backups.areas, value: backup.areas.formatted())
                LabeledContent(.Backups.items, value: backup.items.formatted())
                LabeledContent(.Backups.files, value: backup.files.formatted())
            }
        }
        .disabled(submission.isBusy)
        .toolbar {
            if workspace.canManagePlaces, let details = loader.value {
                Button(.Backups.deleteBackup, systemImage: "trash", role: .destructive) { deleting = true }
                    .disabled(submission.isBusy || details.isWorking || started)
                    .accessibilityIdentifier("delete-backup")
                    .confirmationDialog(
                        Text(.Backups.deleteBackup), isPresented: $deleting, titleVisibility: .visible
                    ) {
                        Button(.Backups.deleteBackup, role: .destructive, action: delete)
                        Button(.Common.cancel, role: .cancel) {}
                    } message: {
                        Text(.Backups.deleteBackupConfirmation)
                    }
            }
        }
        .asks(.constant(nil), with: submission)
        .sheet(isPresented: $restoring) {
            if let backup = loader.value?.backup {
                RestoreSheet(workspace: workspace, backup: backup) {
                    started = true
                    Task { await loader.load() }
                }
            }
        }
        .onChange(of: loader.value?.history.map(\.state)) { old, new in
            guard let new, !new.contains(where: \.isWorking), started || old?.contains(where: \.isWorking) == true
            else { return }
            started = false
            workspace.reload()
        }
        .task(id: waiting) { await loader.followBackup(while: { waiting }) }
    }

    private func delete() {
        submission.run {
            try await workspace.connection.deleteBackup(id, in: workspace.inventory)
        } onSuccess: {
            workspace.reload()
            close()
        }
    }
}

private struct BackupStatus: View {
    let state: BackupState
    let time: Date?
    let error: String

    var body: some View {
        HStack {
            if state.isWorking { ProgressView() }
            Text(verbatim: .facts(time?.moment, String(localized: state.label)))
                .font(.note).foregroundStyle(.brandMuted)
        }
        if !error.isBlank { Text(verbatim: error).foregroundStyle(.brandDanger) }
    }
}
