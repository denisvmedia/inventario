import InventarioCore
import SwiftUI

/// Attaches a file that is on the server already, or hands it over to a form.
struct ExistingFilePicker: View {
    @Environment(\.dismiss) private var dismiss
    @State private var made = Once<FileChoices>()
    @State private var submission = Submission()
    /// The file whose attachment is under way.
    @State private var chosen: Attachment.ID?
    let target: UploadTarget
    let workspace: Workspace
    var service: (any FileChoiceService)?
    /// The files that a form has got here before.
    var taken: Set<Attachment.ID> = []
    /// Gets the file in the place of `target`.
    var choose: ((Attachment) -> Void)?

    var body: some View {
        let choices = made.value {
            FileChoices(in: workspace.inventory, service: service ?? workspace.connection)
        }
        NavigationStack {
            list(of: choices)
                .scrollContentBackground(.hidden)
                .background(Color.brandBackground, ignoresSafeAreaEdges: .all)
                .navigationTitle(Text(.Uploads.attachExistingFile))
                .navigationBarTitleDisplayMode(.inline)
                .searchable(
                    text: Binding { choices.search } set: { choices.search = $0 },
                    placement: .navigationBarDrawer(displayMode: .always), prompt: Text(.Uploads.searchFiles)
                )
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button(role: .close) { dismiss() }
                            .disabled(submission.isBusy)
                            .accessibilityIdentifier("close")
                    }
                }
        }
        .interactiveDismissDisabled(submission.isBusy)
        .onAppear { if choices.rows == nil { choices.load() } }
        .alert(
            Text(submission.failure?.text ?? .Common.errorUnexpected),
            isPresented: Binding { submission.failure != nil } set: { _ in submission.reset() }
        ) {
            Button(.Common.close, role: .cancel) {}
        }
    }

    private func list(of choices: FileChoices) -> some View {
        List {
            ForEach(choices.rows ?? []) { file in
                row(file)
                    .onAppear { choices.showed(file.id) }
                    .listRowBackground(Color.brandSurface)
            }
            ending(of: choices).listRowBackground(Color.clear).listRowSeparator(.hidden)
        }
    }

    private func row(_ file: Attachment) -> some View {
        let isAttached = taken.contains(file.id)
            || file.links.contains { $0.entityType == target.kind.rawValue && $0.entityId == target.entity }
        return Button {
            attach(file)
        } label: {
            HStack(spacing: 14) {
                FileSign(file: file)
                VStack(alignment: .leading, spacing: 2) {
                    FileTitle(file.title).foregroundStyle(isAttached ? .brandMuted : Color.primary)
                    Text(verbatim: isAttached ? String(localized: .Uploads.alreadyAttached) : file.details)
                        .font(.subheadline)
                        .foregroundStyle(.brandMuted)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                if submission.isBusy, chosen == file.id { ProgressView() }
            }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .disabled(isAttached || submission.isBusy)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("pick-file")
    }

    @ViewBuilder private func ending(of choices: FileChoices) -> some View {
        if let failure = choices.failure {
            FailureRow(failure, retry: choices.load)
        } else if let failure = choices.nextFailure {
            FailureRow(failure, retry: choices.loadMore)
        } else if choices.hasMore || choices.rows == nil {
            ProgressLine()
        } else if choices.rows?.isEmpty == true, !choices.isLoading {
            EmptyState(Text(choices.search.isBlank ? .Item.noFiles : .Uploads.noGroupFiles), symbol: "folder")
        }
    }

    private func attach(_ file: Attachment) {
        if let choose {
            choose(file)
            return dismiss()
        }
        chosen = file.id
        submission.run { [service, workspace, target] in
            try await (service ?? workspace.connection).attach(file, to: target)
        } onSuccess: { [workspace] in
            workspace.reload()
            dismiss()
        }
    }
}
