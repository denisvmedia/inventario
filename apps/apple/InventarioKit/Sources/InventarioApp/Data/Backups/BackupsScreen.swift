import InventarioCore
import SwiftUI
import UniformTypeIdentifiers

/// The backups of the inventory. Imports use the same persistent queue as attachments.
struct BackupsScreen: View {
    @Environment(\.open) private var open
    @Environment(Uploads.self) private var uploads
    @State private var loader: PageLoader<[Backup]>
    @State private var creating = false
    @State private var importing = false
    @State private var refusal: Failure?
    private let workspace: Workspace

    init(_ workspace: Workspace) {
        self.workspace = workspace
        _loader = State(initialValue: PageLoader {
            try await workspace.connection.backups(in: workspace.inventory)
        })
    }

    private var target: UploadTarget {
        UploadTarget(owner: workspace.owner, inventory: workspace.inventory.slug, isBackup: true)
    }

    private var waiting: Bool { loader.value?.contains { $0.state.isWorking } == true && loader.failure == nil }

    var body: some View {
        List {
            Group {
                let files = uploads.files(for: target)
                if !files.isEmpty { UploadsRow(files) }
                if let refusal { ErrorText(refusal.uploadText) }
                if let failure = loader.failure {
                    FailureRow(failure) { Task { await loader.load() } }
                }
                if let records = loader.value {
                    rows(records)
                } else if loader.failure == nil {
                    ProgressLine()
                }
            }
            .listRowBackground(Color.brandSurface)
        }
        .pageList(.Backups.webBackups)
        .refreshable { await loader.load() }
        .task(id: workspace.version) {
            await loader.load()
            if let failure = loader.failure { workspace.missed(failure) }
        }
        .task(id: waiting) { await loader.followBackup(while: { waiting }) }
        .toolbar {
            if workspace.canManagePlaces {
                Button(.Backups.importBackup, systemImage: "square.and.arrow.up") { importing = true }
                    .accessibilityIdentifier("import-backup")
                Button(.Backups.makeBackup, systemImage: "plus") { creating = true }
                    .accessibilityIdentifier("make-backup")
            }
        }
        .sheet(isPresented: $creating) {
            MakeBackupSheet(workspace: workspace) { Task { await loader.load() } }
        }
        .fileImporter(isPresented: $importing, allowedContentTypes: [.item]) { result in
            refusal = nil
            switch result {
            case .success(let file):
                guard workspace.canManagePlaces else { refusal = .forbidden; return }
                uploads.take([.document(at: file)], to: target) { refusal = $0 }
            case .failure: refusal = .storage
            }
        }
    }

    @ViewBuilder private func rows(_ records: [Backup]) -> some View {
        if records.isEmpty {
            EmptyState(
                Text(.Backups.backupsEmpty), symbol: "externaldrive", explanation: Text(.Backups.backupsEmptyHint)
            )
            .listRowBackground(Color.clear)
        }
        ForEach(records) { backup in
            Button { open(.backup(id: backup.id)) } label: {
                HStack(spacing: 12) {
                    Image(systemName: backup.state == .failed ? "exclamationmark.triangle" : "externaldrive")
                        .foregroundStyle(backup.state == .failed ? Color.brandDanger : Color.accentColor)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(verbatim: backup.title).foregroundStyle(Color.primary)
                        Text(verbatim: .facts(backup.time?.moment, backup.summary))
                            .font(.note).foregroundStyle(.brandMuted)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    if backup.state.isWorking { ProgressView() }
                    PageArrow()
                }
                .contentShape(.rect)
            }
            .accessibilityIdentifier(backup.state == .done ? "finished-backup" : "backup")
        }
    }
}

extension Backup {
    var title: String { description.isBlank ? String(localized: .Backups.backup) : description }

    fileprivate var summary: String {
        state == .done ? bytes.formatted(.byteCount(style: .file)) : String(localized: state.label)
    }
}

extension BackupState {
    var label: LocalizedStringResource {
        switch self {
        case .waiting: .Backups.jobWaiting
        case .preparing, .running: .Backups.jobRunning
        case .done: .Backups.jobDone
        case .failed: .Backups.jobFailed
        }
    }
}

extension PageLoader {
    /// A pull can finish the job while the timer sleeps. Leaving the page cancels its task.
    func followBackup(
        while waiting: () -> Bool, pause: (Duration) async throws -> Void = { try await Task.sleep(for: $0) }
    ) async {
        while waiting() {
            guard (try? await pause(.seconds(2))) != nil, !Task.isCancelled, waiting() else { return }
            await load()
        }
    }
}
