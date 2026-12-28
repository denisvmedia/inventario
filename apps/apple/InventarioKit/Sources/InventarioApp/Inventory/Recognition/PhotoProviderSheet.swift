import InventarioCore
import SwiftUI

struct PhotoProviderSheet: View {
    @State private var row: PhotoProvider
    @State private var submission = Submission()
    @State private var problem: LocalizedStringResource?
    @State private var deleting = false
    private let original: PhotoProvider
    private let settings: ProviderSettings
    private let service: ProviderService
    private let saved: (ProviderSettings) -> Void
    private let conflict: (Failure) -> Void

    init(
        _ provider: PhotoProvider, settings: ProviderSettings, service: ProviderService,
        saved: @escaping (ProviderSettings) -> Void, conflict: @escaping (Failure) -> Void
    ) {
        original = provider
        _row = State(initialValue: provider)
        self.settings = settings
        self.service = service
        self.saved = saved
        self.conflict = conflict
    }

    var body: some View {
        SheetPage(
            title: row.id.isEmpty ? .Recognition.aiAdd : .Recognition.aiProvider,
            isBusy: submission.isBusy, isEdited: row != original,
            error: problem ?? submission.failure?.text, focus: Int?.none
        ) {
            Section {
                Picker(.Recognition.aiProvider, selection: $row.kind) {
                    Text(verbatim: "Anthropic (Claude)").tag("anthropic")
                    Text(verbatim: "OpenAI").tag("openai")
                }
                TextField(.Form.model, text: $row.model)
                    .accessibilityIdentifier("provider-model")
                    .onChange(of: row.model) { row.model = row.model.cut(to: 100) }
            }
            Section {
                SecureField(.Recognition.aiKey, text: $row.key)
                    .privacySensitive()
                    .hiddenInAppSwitcher()
                    .accessibilityIdentifier("provider-key")
            } footer: {
                if row.id.isEmpty {
                    Text(.Recognition.aiKeyNew)
                } else {
                    Text(.Recognition.aiKeyHint(row.hint))
                    Text(.Recognition.aiKeyKeep)
                }
            }
            Section {
                TextField(.Recognition.aiEndpoint, text: $row.address)
                    .keyboardType(.URL)
                    .onChange(of: row.address) { row.address = row.address.cut(to: 2048) }
            } footer: {
                Text(.Recognition.aiEndpointHint)
            }
            Section {
                Picker(.Recognition.aiEffort, selection: $row.effort) {
                    ForEach(RecognitionEffort.allCases, id: \.self) { Text($0.title) }
                }
                if let error = problem ?? submission.failure?.text { ErrorRow(error) }
                if !row.id.isEmpty {
                    Button(.Common.delete, role: .destructive) { deleting = true }
                        .confirmationDialog(Text(.Common.delete), isPresented: $deleting) {
                            Button(.Common.delete, role: .destructive, action: remove)
                        }
                }
            }
        } action: {
            MainButton(.Recognition.aiCheckAndSave, isBusy: submission.isBusy, action: check)
                .disabled(!row.valid)
        }
        .textInputAutocapitalization(.never)
        .autocorrectionDisabled()
        .onChange(of: row) {
            problem = nil
            submission.reset()
        }
    }

    private func check() {
        problem = nil
        submission.run { [row] in
            try await service.check(row, in: settings)
        } onSuccess: { answer in
            switch answer {
            case .saved(let result): saved(result)
            case .refusedKey: problem = .Recognition.aiTestKey
            case .unavailable: problem = .Recognition.aiTestFailed
            }
        } onFailure: { refused($0) }
    }

    private func remove() {
        problem = nil
        submission.run {
            try await service.save(settings.removing(original))
        } onSuccess: { saved($0) } onFailure: { refused($0) }
    }

    private func refused(_ failure: Failure) {
        if failure == .conflict || failure == .settingsChanged { conflict(failure) }
    }
}
