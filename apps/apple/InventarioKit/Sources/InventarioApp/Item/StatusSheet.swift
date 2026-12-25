import InventarioCore
import SwiftUI

/// Gives an item another status, with the day, a note and, for a sale, the price.
struct StatusSheet: View {
    private enum Field {
        case price, note
    }

    @Environment(\.dismiss) private var dismiss
    @FocusState private var focus: Field?
    @State private var change: StatusChange
    @State private var submission = Submission()
    /// Whether the person has tried to save, so that the form may say what is missing.
    @State private var isAsked = false
    private let first: StatusChange
    private let currency: String
    /// Sends the change. It reads the item again, so a second try can succeed after somebody else's change.
    private let save: (StatusChange) async throws -> Void

    init(
        _ item: Item, currency: String, today: Day = .today(in: .current),
        save: @escaping (StatusChange) async throws -> Void
    ) {
        first = StatusChange(of: item, today: today)
        _change = State(initialValue: first)
        let purchase = item.summary.prices.currency
        self.currency = purchase.isBlank ? currency : purchase
        self.save = save
    }

    var body: some View {
        SheetPage(
            title: .Items.changeStatus, isBusy: submission.isBusy, isEdited: change != first, error: error, focus: focus
        ) {
            Section {
                Picker(selection: $change.status) {
                    ForEach(ItemStatus.allCases, id: \.self) { status in
                        Text(status.label)
                            .tag(ItemStatus?.some(status))
                            .accessibilityIdentifier("status-\(status.rawValue)")
                    }
                } label: {
                    Text(.Items.changeStatus)
                }
                .pickerStyle(.inline)
                .labelsHidden()
                .listRowBackground(Color.brandSurface)
                if let failure = submission.failure { ErrorRow(failure.text) }
            }
            if change.hasDetails { details }
        } action: {
            MainButton(.Common.save, isBusy: submission.isBusy, action: submit).disabled(change.status == nil)
        }
        .onChange(of: change) { submission.reset() }
    }

    private var details: some View {
        Section {
            DatePicker(selection: date, displayedComponents: .date) { Text(.Item.statusDate) }
                // A day is the same everywhere.
                .environment(\.timeZone, .gmt)
                .listRowBackground(Color.brandSurface)
                .accessibilityIdentifier("status-date")
            if change.hasPrice {
                FieldRow(.Item.salePriceLabel(currency), text: $change.price, focus: $focus, .price)
                    .keyboardType(.decimalPad)
                    .accessibilityIdentifier("sale-price")
                if let problem { ErrorRow(problem) }
            }
            NoteRow(name: .Item.notes, text: $change.note)
                .focused($focus, equals: .note)
                .id(Field.note)
        }
    }

    private var date: Binding<Date> {
        Binding { change.date.start } set: { change.date = Day(utc: $0) }
    }

    private var problem: LocalizedStringResource? {
        guard let problem = change.problem else { return nil }
        // A price that is still missing is no mistake until the person wants to save.
        return isAsked || problem == .price && focus != .price ? .Item.amountError : nil
    }

    private var error: LocalizedStringResource? { submission.failure?.text ?? problem }

    private func submit() {
        guard change.problem == nil else {
            isAsked = true
            focus = .price
            return
        }
        submission.run { [save, change] in
            try await save(change)
        } onSuccess: {
            dismiss()
        }
    }
}

/// Text of several lines in a form, with its name above it.
struct NoteRow: View {
    let name: LocalizedStringResource
    /// It can take less than the person has typed.
    @Binding var text: String
    /// What the person has typed, while the owner of the text has made something else of it.
    @State private var wrong: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(name).font(.fieldName).foregroundStyle(.brandMuted).accessibilityHidden(true)
            TextField(name, text: shown, prompt: Text(verbatim: ""), axis: .vertical)
                .lineLimit(2...8)
                .accessibilityIdentifier("status-note")
        }
        .padding(.vertical, 4)
        .listRowBackground(Color.brandSurface)
    }

    /// Hands each key to the owner of the text at once. SwiftUI leaves out calls of `onChange` when several keys come
    /// almost at the same moment.
    private var shown: Binding<String> {
        Binding {
            wrong ?? text
        } set: { typed in
            text = typed
            wrong = text == typed ? nil : typed
            guard wrong != nil else { return }
            // On iOS 26 the field misses a value that changes and goes back in one update, so it first shows it all.
            Task {
                try? await Task.sleep(for: .milliseconds(50))
                if wrong == typed { wrong = nil }
            }
        }
    }
}
