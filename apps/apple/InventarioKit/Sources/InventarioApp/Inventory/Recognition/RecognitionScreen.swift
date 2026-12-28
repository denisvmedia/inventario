import InventarioCore
import SwiftUI

struct RecognitionScreen: View {
    let workspace: Workspace

    init(_ workspace: Workspace) { self.workspace = workspace }

    var body: some View {
        if workspace.inventory.canManagePlaces {
            ProviderPage(ProviderService(workspace.connection, inventory: workspace.inventory))
                .id(workspace.version)
        }
    }
}

/// Both apps use the same provider list and editor. Permission to change the list comes from the server.
public struct ProviderPage: View {
    @State private var loader: PageLoader<ProviderSettings>
    @State private var documents: PageLoader<Bool?>
    @State private var submission = Submission()
    @State private var editing: PhotoProvider?
    @State private var issue: Failure?
    private let service: ProviderService
    private let organization: OrganizationTexts?

    package struct OrganizationTexts {
        package let own, custom, unavailable, allow, hint: LocalizedStringResource

        package init(
            own: LocalizedStringResource, custom: LocalizedStringResource, unavailable: LocalizedStringResource,
            allow: LocalizedStringResource, hint: LocalizedStringResource
        ) {
            self.own = own
            self.custom = custom
            self.unavailable = unavailable
            self.allow = allow
            self.hint = hint
        }
    }

    public init(_ service: ProviderService) {
        self.init(service, organization: nil)
    }

    package init(_ service: ProviderService, organization: OrganizationTexts?) {
        self.organization = organization
        self.service = service
        _loader = State(initialValue: PageLoader { try await service.settings() })
        _documents = State(initialValue: PageLoader { try await service.documents() })
    }

    public var body: some View {
        List {
            Group {
                if let failure = loader.failure { FailureRow(failure) { Task { await load() } } }
                if let settings = loader.value {
                    Section {
                        NoticeRow(settings.source == "tenant" ? organization?.own ?? settings.notice : settings.notice)
                            .accessibilityIdentifier("provider-source")
                        if let issue { ErrorRow(issue.text) }
                        if !settings.allowed { Text(organization?.unavailable ?? .Recognition.aiNotAllowed) }
                    }
                    if settings.allowed {
                        modes(settings)
                        providers(settings)
                        if let organization, let allowed = settings.groupsAllowed {
                            permission(organization, settings, allowed)
                        } else {
                            scans
                        }
                    }
                } else if loader.failure == nil { ProgressLine() }
            }
            .listRowBackground(Color.brandSurface)
        }
        .pageList(.Inventory.recognition)
        .disabled(submission.isBusy)
        .task { await load() }
        .refreshable { if !submission.isBusy { await load() } }
        .sheet(item: $editing) { provider in
            if let settings = loader.value {
                PhotoProviderSheet(provider, settings: settings, service: service, saved: saved, conflict: failed)
            }
        }
    }

    private func permission(_ texts: OrganizationTexts, _ settings: ProviderSettings, _ allowed: Bool) -> some View {
        Section {
            if service.editable {
                Toggle(texts.allow, isOn: Binding {
                    allowed
                } set: { enabled in
                    var next = settings
                    next.groupsAllowed = enabled
                    save(next)
                })
            } else {
                LabeledContent(texts.allow) { Text(allowed ? .Item.yes : .Item.no) }
            }
        } footer: {
            Text(texts.hint)
        }
    }

    private func modes(_ settings: ProviderSettings) -> some View {
        Section {
            ForEach(RecognitionMode.allCases, id: \.self) { mode in
                if !service.editable {
                    if settings.mode == mode { Label(mode.title, systemImage: "checkmark.circle.fill") }
                } else {
                    modeButton(mode, settings)
                }
            }
        }
    }

    private func modeButton(_ mode: RecognitionMode, _ settings: ProviderSettings) -> some View {
        Button {
            if mode == .custom && settings.providers.isEmpty {
                editing = PhotoProvider()
            } else if mode != settings.mode {
                var next = settings
                next.mode = mode
                save(next)
            }
        } label: {
            HStack {
                Image(systemName: settings.mode == mode ? "checkmark.circle.fill" : "circle")
                    .accessibilityHidden(true)
                VStack(alignment: .leading) {
                    Text(mode.title).foregroundStyle(.primary)
                    Text(mode == .custom ? organization?.custom ?? mode.hint : mode.hint)
                        .font(.note).foregroundStyle(.brandMuted)
                }
            }
        }
        .accessibilityAddTraits(settings.mode == mode ? .isSelected : [])
        .accessibilityIdentifier("mode-\(mode.rawValue)")
    }

    @ViewBuilder private func providers(_ settings: ProviderSettings) -> some View {
        if !settings.providers.isEmpty {
            Section {
                if service.editable {
                    ForEach(settings.providers) { provider in
                        HStack {
                            Button { editing = provider } label: { description(provider) }
                            if provider.id != settings.providers.first?.id {
                                Button(.Recognition.aiTryFirst, systemImage: "arrow.up") {
                                    save(settings.promoting(provider))
                                }
                                .labelStyle(.iconOnly)
                            }
                        }
                        .buttonStyle(.borderless)
                    }
                    .onMove { offsets, index in
                        var next = settings
                        next.providers.move(fromOffsets: offsets, toOffset: index)
                        save(next)
                    }
                } else {
                    ForEach(settings.providers) { provider in description(provider) }
                }
                if service.editable && settings.providers.count < ProviderSettings.limit {
                    Button(.Recognition.aiAdd) { editing = PhotoProvider() }
                }
            } header: {
                SectionName(.Recognition.aiProviders)
            }
        }
    }

    private func description(_ provider: PhotoProvider) -> some View {
        VStack(alignment: .leading) {
            Text(verbatim: provider.name)
            Text(verbatim: provider.model)
            Text(.Recognition.aiKeyHint(provider.hint)).font(.note)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder private var scans: some View {
        if let failure = documents.failure {
            FailureRow(failure) { Task { await documents.load() } }
        } else if let value = documents.value ?? nil {
            Section {
                Toggle(.Recognition.aiDocuments, isOn: Binding {
                    value
                } set: { enabled in
                    issue = nil
                    submission.run {
                        try await service.scan(enabled)
                    } onSuccess: { documents.take(enabled) } onFailure: { failed($0) }
                })
            } footer: {
                Text(.Recognition.aiDocumentsHint)
            }
        }
    }

    private func load() async {
        await loader.load()
        if loader.value?.allowed == true { await documents.load() }
    }

    private func save(_ settings: ProviderSettings) {
        issue = nil
        submission.run { try await service.save(settings) } onSuccess: { saved($0) } onFailure: { failed($0) }
    }

    private func saved(_ settings: ProviderSettings) {
        editing = nil
        issue = nil
        loader.take(settings)
        Task { await documents.load() }
    }

    private func failed(_ failure: Failure) {
        issue = failure
        if failure == .settingsChanged || failure == .conflict {
            editing = nil
            Task { await load() }
        }
    }
}
