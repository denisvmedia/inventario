import InventarioCore
import SwiftUI

/// The records that a change to several could not be applied to.
struct Refusals {
    struct Row {
        let name: String
        let reason: ChangeResult.Reason
    }

    /// How many records of which kind stayed as they were.
    let title: LocalizedStringResource
    let rows: [Row]
    /// A later request failed. The earlier ones still count.
    var stopped: Failure?
    var changed: Int = 0
}

struct RefusalSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var typeSize
    let refusals: Refusals

    var body: some View {
        NavigationStack {
            List {
                Section {
                    ForEach(Array(refusals.rows.enumerated()), id: \.offset) { _, row in
                        VStack(alignment: .leading, spacing: 2) {
                            Text(verbatim: row.name)
                            Text(row.reason.text).font(.subheadline).foregroundStyle(.brandMuted)
                        }
                        .accessibilityElement(children: .combine)
                        .accessibilityIdentifier("refusal")
                    }
                    .listRowBackground(Color.brandSurface)
                } header: {
                    // It is too long for the bar.
                    if let stopped = refusals.stopped {
                        ErrorText(stopped.text)
                        Text(.Bulk.bulkChanged(refusals.changed))
                            .foregroundStyle(Color.primary)
                            .textCase(nil)
                    }
                    if !refusals.rows.isEmpty {
                        Text(refusals.title)
                            .font(.title3.weight(.semibold))
                            .foregroundStyle(Color.primary)
                            .textCase(nil)
                            .accessibilityAddTraits(.isHeader)
                    }
                }
            }
            .contentMargins(.top, 4, for: .scrollContent)
            .scrollContentBackground(.hidden)
            .pageBackground()
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(role: .close) { dismiss() }.accessibilityIdentifier("close")
                }
            }
        }
        .presentationDetents(typeSize.isAccessibilitySize ? [.large] : [.medium, .large])
    }
}

extension ChangeResult.Reason {
    var text: LocalizedStringResource {
        switch self {
        case .lent: .Bulk.bulkLent
        case .missing: .Bulk.bulkMissing
        case .refused: .Bulk.bulkRefused
        }
    }
}
