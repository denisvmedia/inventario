import InventarioApp
import InventarioCore
import SwiftUI

enum JobKind: String, CaseIterable {
    case export, `import`, restore, thumbnail, intake
    case currency = "currency-migration"
    case personal = "personal-data-export"

    var title: LocalizedStringResource {
        switch self {
        case .export: .Office.jobExport
        case .import: .Office.jobImport
        case .restore: .Office.jobRestore
        case .thumbnail: .Office.jobThumbnail
        case .intake: .Office.jobIntake
        case .currency: .Office.jobCurrency
        case .personal: .Office.jobPersonalData
        }
    }
}

extension OfficeRow {
    var kind: String { self["job_type"].text }
    var kindTitle: String {
        if let kind = JobKind(rawValue: kind) { return String(localized: kind.title) }
        return kind
    }
    var jobTitle: String { self["title"].text.isEmpty ? kindTitle : self["title"].text }
}

struct JobList: View {
    @Environment(Office.self) private var office
    let openTenant: (String) -> Void
    @State private var choosing = false
    @State private var discarding = false
    @State private var selected: OfficeRow?
    @State private var kind = ""
    @State private var tenant: OfficeRow?

    var body: some View {
        OfficeRows(list: .jobs(tenant?.id ?? ""), filter: kind) {
            Picker(.Office.jobKind, selection: $kind) {
                Text(.Office.allKinds).tag("")
                ForEach(JobKind.allCases, id: \.self) { type in Text(type.title).tag(type.rawValue) }
            }
            Button { choosing = true } label: {
                LabeledContent(.Office.tenant, value: tenant?.name ?? String(localized: .Office.allTenants))
            }
            if office.full {
                Button(.Office.discardOlder, role: .destructive) { discarding = true }
                    .accessibilityIdentifier("discard-older")
            }
        } row: { job in
            OfficeLink { selected = job } content: {
                Text(verbatim: job.jobTitle).font(.headline)
                if job.jobTitle != job.kindTitle { Text(verbatim: job.kindTitle) }
                Text(verbatim: job["tenant_name"].text)
                if !job["group_name"].text.isEmpty { Text(verbatim: job["group_name"].text) }
                if let date = job["failed_at"].moment { Text(date.formatted()) }
                Text(verbatim: job["error"].text).lineLimit(2).foregroundStyle(.brandDanger)
            }
        }
        .sheet(isPresented: $choosing) {
            NavigationStack {
                TenantList {
                    tenant = nil
                    choosing = false
                } open: { chosen in
                    tenant = chosen
                    choosing = false
                }
                .navigationTitle(Text(.Office.tenant))
                .toolbar { Button(.Shared.cancel, role: .cancel) { choosing = false } }
            }
        }
        .sheet(isPresented: $discarding) { DiscardOlder(kind: kind, tenant: tenant) }
        .sheet(item: $selected) { job in JobSheet(job: job, openTenant: openTenant) }
    }
}

struct JobSheet: View {
    @Environment(Office.self) private var office
    @Environment(\.dismiss) private var dismiss
    let job: OfficeRow
    let openTenant: (String) -> Void
    @State private var submission = Submission()
    @State private var confirming = false

    var body: some View {
        NavigationStack {
            List {
                LabeledContent(.Office.jobKind, value: job.kindTitle)
                LabeledContent(.Office.tenant, value: job["tenant_name"].text)
                if !job["group_name"].text.isEmpty {
                    LabeledContent(.Office.inventory, value: job["group_name"].text)
                }
                if let date = job["failed_at"].moment { LabeledContent(.Office.jobFailedAt, value: date.formatted()) }
                if let attempts = job["attempts"].int, attempts > 0 {
                    LabeledContent(.Office.jobAttempts, value: String(attempts))
                }
                if job["error"].text.isEmpty {
                    Text(.Office.jobNoReason)
                } else {
                    Text(verbatim: job["error"].text).textSelection(.enabled)
                }
                if let failure = submission.failure { ErrorText(failure.text) }
                if submission.isBusy { ProgressView() }
                if job["retryable"].flag == true {
                    Button(.Office.retry) { act(OfficeCalls.retry) }
                } else {
                    Text(.Office.jobNotRetryable).foregroundStyle(.brandMuted)
                }
                if office.full {
                    Button(.Office.discardJob, role: .destructive) { confirming = true }
                    .alert(Text(.Office.discardJob), isPresented: $confirming) {
                        Button(.Shared.cancel, role: .cancel) {}
                        Button(.Office.discardJob, role: .destructive) { act(OfficeCalls.discard) }
                    } message: { Text(.Office.discardJobText) }
                }
                if !job.tenantID.isEmpty {
                    Button(.Office.openTenant) {
                        dismiss()
                        openTenant(job.tenantID)
                    }
                }
            }
            .navigationTitle(job.jobTitle)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { Button(.Shared.cancel, role: .cancel) { dismiss() } }
        }
        .disabled(submission.isBusy)
        .interactiveDismissDisabled(submission.isBusy)
    }

    private func act(_ operation: APIOperation) {
        submission.run {
            do {
                _ = try await office.connection.api(operation, job.kind, job.id)
                return operation == OfficeCalls.retry ? LocalizedStringResource.Office.jobQueued : .Office.jobDiscarded
            } catch Failure.missing {
                return .Office.jobGone
            }
        } onSuccess: { message in
            dismiss()
            office.changed(message)
        }
    }
}

struct DiscardOlder: View {
    @Environment(Office.self) private var office
    let kind: String
    let tenant: OfficeRow?
    @State private var date = (Day.today() + -30).start
    @State private var counted: Day?
    @State private var count = 0
    @State private var error: Failure?
    private var day: Day { Day(utc: date) }

    var body: some View {
        OfficeForm(
            title: .Office.discardOlderTitle, button: .Office.discardJob, danger: true,
            valid: counted == day && count > 0 && day <= .today()
        ) {
            Text(.Office.discardOlderText)
            LabeledContent(.Office.appliesTo) {
                VStack(alignment: .trailing) {
                    Text(JobKind(rawValue: kind)?.title ?? .Office.allKinds)
                    Text(verbatim: tenant?.name ?? String(localized: .Office.allTenants))
                }
            }
            DatePicker(.Office.failedBefore, selection: $date, in: ...Date.now, displayedComponents: .date)
                .environment(\.timeZone, .gmt)
            if let error {
                FailureRow(error) { Task { await preview() } }
            } else if counted == day {
                Text(.Office.failedJobCount(count))
            } else {
                ProgressView { Text(.Office.counting) }
            }
        } submit: {
            guard counted == day, count > 0, day <= .today() else { throw Failure.invalidFields }
            _ = try await ask(dryRun: false)
        }
        .task(id: day) { await preview() }
    }

    private func preview() async {
        counted = nil
        error = nil
        let target = day
        do {
            let number = try await ask(dryRun: true)
            guard !Task.isCancelled, target == day else { return }
            count = number
            counted = target
        } catch {
            if target == day && !Task.isCancelled { self.error = error as? Failure }
        }
    }

    private func ask(dryRun: Bool) async throws -> Int {
        let query = [
            "type": kind, "tenantID": tenant?.id ?? "", "failed_before": day.text, "dry_run": dryRun ? "true" : ""
        ]
        let result = try await office.connection.api(OfficeCalls.bulk, query: query.parameters)
        guard let number = result["meta"]["discarded"].int else { throw Failure.unexpected }
        return number
    }
}
