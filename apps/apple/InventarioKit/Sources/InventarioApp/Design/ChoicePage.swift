import SwiftUI

/// A row of a list of choices, with a check when it is the chosen one. `warning` says that the choice takes something
/// away.
struct ChoiceRow: View {
    @ScaledMetric(relativeTo: .body) private var symbolWidth = 28
    let text: Text
    var symbol: String?
    let isChosen: Bool
    var warning: LocalizedStringResource?
    let choose: () -> Void

    var body: some View {
        Button(action: choose) {
            HStack(spacing: 14) {
                if let symbol { Image(systemName: symbol).foregroundStyle(.tint).frame(width: symbolWidth) }
                VStack(alignment: .leading, spacing: 2) {
                    text.foregroundStyle(Color.primary)
                    if let warning { Text(warning).font(.note).foregroundStyle(.brandDanger) }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                if isChosen {
                    Image(systemName: "checkmark").fontWeight(.semibold).foregroundStyle(.tint)
                } else if warning != nil {
                    Image(systemName: "xmark").fontWeight(.semibold).foregroundStyle(.brandDanger)
                }
            }
            .contentShape(.rect)
        }
        .accessibilityAddTraits(isChosen ? .isSelected : [])
        .listRowBackground(Color.brandSurface)
    }
}

/// The page of a choice. A long one can be searched.
struct ChoicePage<Rows: View>: View {
    @State private var text = ""
    let title: LocalizedStringResource
    let count: Int
    @ViewBuilder let rows: (String) -> Rows

    var body: some View {
        let list = List { rows(text.trimmingCharacters(in: .whitespaces)) }
            .contentMargins(.top, 4, for: .scrollContent)
            .scrollContentBackground(.hidden)
            .pageBackground()
            .navigationTitle(Text(title))
            .navigationBarTitleDisplayMode(.inline)
        if count > 12 {
            list.searchable(text: $text, placement: .navigationBarDrawer(displayMode: .always))
        } else {
            list
        }
    }
}

extension String {
    /// Whether the text that a person has typed into a list of choices finds this one.
    func isFound(by text: String) -> Bool { text.isEmpty || localizedStandardContains(text) }
}
