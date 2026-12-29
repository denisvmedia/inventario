import InventarioCore
import SwiftUI

/// Every entry has a name, followed by its own controls. The server sees only a validated form.
struct EntryForm<Fields: View>: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(Banners.self) private var banners: Banners?
    @State private var submission = Submission()
    @State private var removal: Deletion?
    @State private var isConfirming = false
    @State private var name: String
    @FocusState private var focus: String?

    private let workspace: Workspace
    private let title: LocalizedStringResource
    private let label: LocalizedStringResource
    private let initial: String
    private let limit: Int
    private let deletion: Deletion?
    private let problem: LocalizedStringResource?
    private let warning: LocalizedStringResource?
    private let saved: LocalizedStringResource?
    private let change: (String) -> OrganizationChange
    private let fields: (FocusState<String?>.Binding) -> Fields

    init(
        _ workspace: Workspace, title: LocalizedStringResource, label: LocalizedStringResource,
        name: String?, limit: Int, deletion: Deletion?, problem: LocalizedStringResource? = nil,
        warning: LocalizedStringResource? = nil, saved: LocalizedStringResource? = nil,
        change: @escaping (String) -> OrganizationChange,
        @ViewBuilder fields: @escaping (FocusState<String?>.Binding) -> Fields
    ) {
        self.workspace = workspace
        self.title = title
        self.label = label
        initial = name ?? ""
        _name = State(initialValue: initial)
        self.limit = limit
        self.deletion = deletion
        self.problem = problem
        self.warning = warning
        self.saved = saved
        self.change = change
        self.fields = fields
    }

    var body: some View {
        SheetPage(title: title, isBusy: submission.isBusy, isEdited: true, error: problem, focus: focus) {
            Section {
                FieldRow(label, text: $name.limited(to: limit), focus: $focus, "name")
                    .accessibilityIdentifier("entry-name")
                fields($focus)
                if let problem { ErrorRow(problem) }
            }
            .listRowBackground(Color.brandSurface)
            .disabled(submission.isBusy)
            if let deletion {
                Button(.Common.delete, role: .destructive) { removal = deletion }
                    .disabled(submission.isBusy)
                    .listRowBackground(Color.brandSurface)
                    .accessibilityIdentifier("delete-entry")
            }
        } action: {
            MainButton(.Common.save, isBusy: submission.isBusy) {
                if warning == nil { save() } else { isConfirming = true }
            }
            .disabled(name.isBlank || problem != nil || !workspace.canWrite)
        }
        .onAppear { if initial.isEmpty { focus = "name" } }
        .alert(Text(warning ?? .Common.save), isPresented: $isConfirming) {
            Button(.Common.save, role: .destructive, action: save)
            Button(.Common.cancel, role: .cancel) {}
        }
        .confirmDeletion($removal, in: workspace, with: submission) { dismiss() }
    }

    private func save() {
        let request = change(name)
        submission.run {
            try await workspace.connection.organize(request, in: workspace.inventory)
        } onSuccess: {
            workspace.reload()
            dismiss()
            if let saved { banners?.show(saved) }
        }
    }
}

extension Binding where Value == String {
    func limited(to limit: Int) -> Self {
        Binding { wrappedValue } set: { wrappedValue = $0.cut(to: limit) }
    }
}
