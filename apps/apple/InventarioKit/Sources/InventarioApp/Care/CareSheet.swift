import InventarioCore
import SwiftUI

/// The fields of the forms that can have the keyboard.
enum CareField {
    case name, contact, notes, cost, currency, interval, link
}

/// The form for a new record or for an open one. Its fields depend on the kind.
struct CareSheet: View {
    @Environment(\.dismiss) private var dismiss
    @FocusState private var focus: CareField?
    @State private var fields: CareFields
    @State private var submission = Submission()
    /// Whether the person has tried to save, so that the form may say what is wrong.
    @State private var isAsked = false
    @State private var asksForDeletion = false
    private let first: CareFields
    private let today: Day
    private let isNew: Bool
    private let save: (CareFields) async throws -> Void
    private let delete: (() async throws -> Void)?

    init(
        _ kind: CareKind, currency: String, today: Day = .today(in: .current),
        save: @escaping (CareFields) async throws -> Void
    ) {
        first = CareFields(kind, today: today, currency: currency)
        _fields = State(initialValue: first)
        self.today = today
        isNew = true
        self.save = save
        delete = nil
    }

    init(
        _ record: CareRecord, currency: String, today: Day = .today(in: .current),
        save: @escaping (CareFields) async throws -> Void, delete: @escaping () async throws -> Void
    ) {
        var fields = record.fields
        if fields.currency.isBlank { fields.currency = currency }
        first = fields
        _fields = State(initialValue: fields)
        self.today = today
        isNew = false
        self.save = save
        self.delete = delete
    }

    var body: some View {
        SheetPage(
            title: isNew ? fields.kind.addLabel : fields.kind.editLabel, isBusy: submission.isBusy,
            isEdited: fields != first, error: error, focus: focus
        ) {
            rows
            if let failure = submission.failure { Section { ErrorRow(failure.text) } }
            if delete != nil { deletion }
        } action: {
            MainButton(.Common.save, isBusy: submission.isBusy, action: submit).disabled(fields.isIncomplete)
        }
        .onAppear { if isNew { focus = .name } }
        .onChange(of: fields) { old, new in
            if old.link != new.link { isAsked = false }
            submission.reset()
        }
    }

    @ViewBuilder private var rows: some View {
        switch fields.kind {
        case .loans: loan
        case .services: service
        case .reminders: ReminderRows(fields: $fields, focus: $focus)
        case .maintenance: maintenance
        case .supplies: supply
        }
    }

    // MARK: - The kinds

    @ViewBuilder private var loan: some View {
        Section {
            name(.Care.borrower, next: .contact)
            FieldRow(.Care.contact, text: $fields.contact, focus: $focus, .contact)
                .accessibilityIdentifier("care-contact")
        }
        Section {
            OptionalDayRows(name: .Care.dueBack, day: $fields.due, usual: today + 7)
            start(.Care.lentOn)
        }
        Section { notes(.Item.notes) }
    }

    @ViewBuilder private var service: some View {
        Section {
            name(.Care.serviceProvider, next: .contact)
            FieldRow(.Care.contact, text: $fields.contact, focus: $focus, .contact)
                .accessibilityIdentifier("care-contact")
            notes(.Care.serviceReason)
        }
        Section {
            if first.due == nil {
                OptionalDayRows(name: .Care.expectedBack, day: $fields.due, usual: today + 7)
            } else {
                // The server keeps this day when a change says that there is none.
                CareDayRow(name: .Care.expectedBack, day: day($fields.due))
            }
            start(.Care.sentOn)
        }
        Section { CostRows(fields: $fields, focus: $focus, isAsked: isAsked) }
    }

    @ViewBuilder private var maintenance: some View {
        Section {
            name(.Care.maintenanceTitle, next: nil)
        }
        Section {
            FieldRow(
                .Care.maintenanceInterval, text: $fields.interval, hint: .Care.maintenanceIntervalHint, focus: $focus,
                .interval
            )
            .keyboardType(.count)
            .accessibilityIdentifier("care-interval")
            CareDayRow(name: .Care.nextDue, day: day($fields.due))
            Toggle(isOn: $fields.isOn) {
                Text(.Care.maintenanceActive)
                Text(.Care.maintenanceActiveHint).foregroundStyle(.brandMuted)
            }
            .listRowBackground(Color.brandSurface)
            .accessibilityIdentifier("care-is-on")
        }
        Section { notes(.Item.notes) }
    }

    private var supply: some View {
        Section {
            name(.Care.supplyName, next: .link)
            FieldRow(.Care.supplyUrl, text: $fields.link, prompt: "https://", focus: $focus, .link)
                .keyboardType(.URL)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .accessibilityIdentifier("care-link")
            if isLinkWrong { ErrorRow(.Item.webAddressError) }
            notes(.Item.notes)
        }
    }

    // MARK: - The rows

    private func name(_ label: LocalizedStringResource, next: CareField?) -> some View {
        FieldRow(label, text: $fields.name, focus: $focus, .name, next: next)
            .textInputAutocapitalization(.sentences)
            .accessibilityIdentifier("care-name")
    }

    private func notes(_ label: LocalizedStringResource) -> some View {
        LongFieldRow(label, text: $fields.notes, focus: $focus, .notes).accessibilityIdentifier("care-notes")
    }

    /// The day on which the item has left never changes later.
    @ViewBuilder private func start(_ label: LocalizedStringResource) -> some View {
        if isNew { CareDayRow(name: label, day: day($fields.start)) }
    }

    private func day(_ day: Binding<Day?>) -> Binding<Day> {
        Binding { day.wrappedValue ?? today } set: { day.wrappedValue = $0 }
    }

    private var deletion: some View {
        Section {
            Button(fields.kind.deleteLabel, role: .destructive) { asksForDeletion = true }
                .frame(maxWidth: .infinity)
                .disabled(submission.isBusy)
                .listRowBackground(Color.brandSurface)
                .accessibilityIdentifier("delete-care")
        }
        .alert(Text(fields.kind.deleteLabel), isPresented: $asksForDeletion) {
            Button(.Common.delete, role: .destructive) {
                if let delete { submission.run(delete) { dismiss() } }
            }
            .accessibilityIdentifier("confirm-delete")
            Button(.Common.cancel, role: .cancel) {}
        } message: {
            Text(.Care.deleteRecordConfirmation(first.name))
        }
    }

    // MARK: - Saving

    private var isLinkWrong: Bool { isAsked && fields.kind == .supplies && WebAddress(fields.link) == nil }

    private var error: LocalizedStringResource? {
        if let failure = submission.failure { return failure.text }
        if isLinkWrong { return .Item.webAddressError }
        return CostRows.error(of: fields, isAsked: isAsked, focus: focus)
    }

    private func submit() {
        if fields.kind == .supplies, WebAddress(fields.link) == nil { return refuse(.link) }
        if let problem = fields.problem { return refuse(problem == .cost ? .cost : .currency) }
        guard isNew || fields != first else { return dismiss() }
        submission.run { [save, fields] in
            try await save(fields)
        } onSuccess: {
            dismiss()
        }
    }

    private func refuse(_ field: CareField) {
        isAsked = true
        focus = field
    }
}
