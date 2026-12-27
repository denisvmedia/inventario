import InventarioCore
import SwiftUI

/// The work of the server for this inventory that has failed.
struct FailedJobsScreen: View {
    @State private var loader: PageLoader<[FailedJob]>
    @State private var submission = Submission()
    private let workspace: Workspace

    init(_ workspace: Workspace) {
        self.workspace = workspace
        _loader = State(initialValue: PageLoader { [connection = workspace.connection] in
            try await connection.failedJobs(of: workspace.inventory)
        })
    }

    var body: some View {
        AccountPage(title: .Inventory.failedJobs, workspace: workspace, loader: loader) { jobs in
            if jobs.isEmpty {
                EmptyState(Text(.Inventory.failedJobsEmpty), symbol: "checkmark.circle")
                    .listRowBackground(Color.clear)
            }
            ForEach(jobs) { job in
                JobRow(job: job) { retry(job) }
            }
        }
        .disabled(submission.isBusy)
        .asks(.constant(nil), with: submission)
    }

    private func retry(_ job: FailedJob) {
        submission.run {
            try await workspace.connection.retry(job, of: workspace.inventory)
            await loader.load()
        } onSuccess: {}
    }
}

private struct JobRow: View {
    @Environment(\.dynamicTypeSize) private var typeSize
    let job: FailedJob
    let retry: () -> Void

    var body: some View {
        let layout = typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8)) : AnyLayout(HStackLayout(spacing: 12))
        layout {
            Label {
                VStack(alignment: .leading, spacing: 2) {
                    if !job.title.isBlank { Text(verbatim: job.title) }
                    if let time = job.time { Text(verbatim: time.moment).font(.note).foregroundStyle(.brandMuted) }
                    Text(verbatim: job.error).font(.note).foregroundStyle(.brandMuted).lineLimit(3)
                }
            } icon: {
                Image(systemName: "exclamationmark.triangle").foregroundStyle(.tint)
            }
            .labelStyle(.row)
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("failed-job")
            if job.canRetry {
                Button(.Common.retry, action: retry)
                    .buttonStyle(.borderless)
                    .accessibilityLabel(Text(verbatim: "\(String(localized: .Common.retry)), \(job.title)"))
                    .accessibilityIdentifier("retry-job")
            }
        }
    }
}
