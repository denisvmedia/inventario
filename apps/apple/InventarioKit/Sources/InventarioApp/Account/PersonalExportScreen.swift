import InventarioCore
import SwiftUI

/// The archives with everything that the server knows about the person.
struct PersonalExportScreen: View {
    /// How long the page waits before it asks again whether an archive is ready.
    private static let pause = Duration.seconds(4)

    @Environment(Person.self) private var person
    @Environment(Banners.self) private var banners: Banners?
    @State private var loader: PageLoader<PersonalCopyList>
    @State private var submission = Submission()
    @State private var now = Date.now
    private let workspace: Workspace
    private let service: any CopyService

    init(_ workspace: Workspace) {
        self.workspace = workspace
        let service: any CopyService = workspace.connection
        self.service = service
        _loader = State(initialValue: PageLoader { try await service.personalCopies() })
    }

    var body: some View {
        let downloads = person.downloads
        AccountPage(title: .Account.personalExport, workspace: workspace, loader: loader) { list in
            Section {
                request(list)
                if let failure = submission.failure { ErrorText(failure.text) }
            } footer: {
                VStack(alignment: .leading, spacing: 8) {
                    Text(.Account.personalExportIntro)
                    if let next = list.nextRequest, next > now, !list.isBeingPrepared {
                        Text(.Account.exportWait(next.moment))
                    }
                }
                .foregroundStyle(.brandMuted)
            }
            if !list.copies.isEmpty {
                Section {
                    ForEach(list.copies) { CopyRow(copy: $0, downloads: downloads) }
                }
            }
        }
        .task(id: loader.value?.isBeingPrepared) { await follow() }
        .task(id: loader.value?.nextRequest) {
            now = .now
            guard let next = loader.value?.nextRequest, next > now else { return }
            try? await Task.sleep(for: .seconds(next.timeIntervalSince(now)))
            now = .now
        }
        .onAppear { downloads.isPageInSight = true }
        .onDisappear { downloads.isPageInSight = false }
        .fileExporter(
            isPresented: Binding { downloads.isPageInSight && downloads.arrived != nil } set: { _ in },
            item: downloads.arrived, contentTypes: [.gzip], defaultFilename: downloads.arrived?.file.lastPathComponent
        ) { result in
            downloads.finish()
            if case .success = result { banners?.show(.Account.fileSaved) }
        } onCancellation: {
            downloads.finish()
        }
    }

    private func request(_ list: PersonalCopyList) -> some View {
        Button {
            submission.run {
                try await service.requestPersonalCopy()
                await loader.load()
            } onSuccess: { _ in }
        } label: {
            HStack {
                Text(.Account.requestExport).frame(maxWidth: .infinity, alignment: .leading)
                if submission.isBusy { ProgressView() }
            }
        }
        .disabled(submission.isBusy || !list.allowsRequest(at: now))
        .accessibilityIdentifier("request-copy")
    }

    /// Loads again and again as long as the server prepares an archive.
    private func follow() async {
        while loader.value?.isBeingPrepared == true {
            guard (try? await Task.sleep(for: Self.pause)) != nil else { return }
            await loader.load()
        }
    }
}

private struct CopyRow: View {
    @Environment(\.dynamicTypeSize) private var typeSize
    let copy: PersonalCopy
    let downloads: CopyDownloads

    var body: some View {
        let layout = typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8)) : AnyLayout(HStackLayout(spacing: 12))
        layout {
            VStack(alignment: .leading, spacing: 2) {
                Text(copy.state.title)
                Text(verbatim: .facts(copy.requested?.moment, size)).font(.note).foregroundStyle(.brandMuted)
                if let failure = downloads.failure, failure.copy == copy.id { ErrorText(failure.failure.text) }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("copy-state")
            if copy.isBeingPrepared || downloads.current == copy.id {
                ProgressView()
            } else if copy.state == .done {
                Button(.Account.download) { downloads.start(copy) }
                    .buttonStyle(.borderless)
                    .disabled(downloads.current != nil)
                    .accessibilityIdentifier("download-copy")
            }
        }
    }

    private var size: String? {
        guard copy.state == .done else { return nil }
        return .facts(String(localized: .Account.itemCount(copy.items)), copy.bytes.formatted(.byteCount(style: .file)))
    }
}

extension PersonalCopy.State {
    fileprivate var title: LocalizedStringResource {
        switch self {
        case .waiting: .Account.jobWaiting
        case .running: .Account.jobRunning
        case .done: .Account.jobDone
        case .failed: .Account.jobFailed
        }
    }
}
