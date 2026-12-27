import InventarioCore
import SwiftUI

/// Says that an item is back or that its maintenance is done, on which day, and what a repair has cost.
struct FinishSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var typeSize
    @FocusState private var focus: CareField?
    @State private var finish: CareFinish
    @State private var submission = Submission()
    @State private var isAsked = false
    private let first: CareFinish
    private let save: (CareFinish) async throws -> Void

    init(
        _ record: CareRecord, currency: String, today: Day = .today(in: .current),
        save: @escaping (CareFinish) async throws -> Void
    ) {
        first = CareFinish(record, today: today, currency: currency)
        _finish = State(initialValue: first)
        self.save = save
    }

    var body: some View {
        let labels = first.record.kind.finishLabels
        SheetPage(
            title: labels?.title ?? .Common.save, isBusy: submission.isBusy, isEdited: finish != first, error: error,
            focus: focus
        ) {
            Section {
                Label {
                    Text(verbatim: first.record.heading)
                } icon: {
                    Image(systemName: first.record.kind.symbol)
                }
                .accessibilityIdentifier("finish-record")
                .listRowBackground(Color.brandSurface)
                CareDayRow(name: .Item.statusDate, day: $finish.day)
                if first.record.kind == .services {
                    CostRows(fields: $finish.fields, focus: $focus, isAsked: isAsked)
                }
                if let failure = submission.failure { ErrorRow(failure.text) }
            }
        } action: {
            MainButton(labels?.button ?? .Common.save, isBusy: submission.isBusy, action: submit)
        }
        .onChange(of: finish) { submission.reset() }
        .presentationDetents(typeSize.isAccessibilitySize ? [.large] : [.medium, .large])
    }

    private var error: LocalizedStringResource? {
        submission.failure?.text ?? CostRows.error(of: finish.fields, isAsked: isAsked, focus: focus)
    }

    private func submit() {
        if let problem = finish.fields.problem {
            isAsked = true
            focus = problem == .cost ? .cost : .currency
            return
        }
        submission.run { [save, finish] in
            try await save(finish)
        } onSuccess: {
            dismiss()
        }
    }
}
