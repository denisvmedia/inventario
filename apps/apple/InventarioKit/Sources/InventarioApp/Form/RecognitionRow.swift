import InventarioCore
import SwiftUI

/// What the server says about the photos, between the photos and the name.
struct RecognitionRow: View {
    let model: FormModel

    var body: some View {
        if let text = model.recognitionText, let state = model.form?.recognized?.state {
            Section {
                VStack(alignment: .leading, spacing: 10) {
                    // In large text, the button is below the words.
                    ViewThatFits(in: .horizontal) {
                        HStack(spacing: 12) {
                            words(text, state).frame(minWidth: 200, maxWidth: .infinity, alignment: .leading)
                            button(state)
                        }
                        VStack(alignment: .leading, spacing: 10) {
                            words(text, state)
                            button(state)
                        }
                    }
                    if state == .running {
                        ProgressView().progressViewStyle(.linear).accessibilityHidden(true)
                    }
                }
                .padding(.vertical, 4)
                .listRowBackground(Color.brandSurface)
            }
        }
    }

    private func words(_ text: LocalizedStringResource, _ state: RecognizedPhotos.State) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Image(systemName: state == .failed ? "exclamationmark.circle" : "sparkles")
                .foregroundStyle(.tint)
                .symbolEffect(.pulse, isActive: state == .running)
            Text(text).fixedSize(horizontal: false, vertical: true)
        }
        .font(.note)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("recognition")
    }

    @ViewBuilder private func button(_ state: RecognizedPhotos.State) -> some View {
        Group {
            if state == .failed {
                Button(.Common.retry, action: model.recognize).accessibilityIdentifier("recognize-again")
            } else if state == .done, model.products.count > 1 {
                Button(.Camera.choose) { model.view.sheet = .products }.accessibilityIdentifier("choose-product")
            }
        }
        .buttonStyle(.bordered)
        .disabled(!model.isEditable)
    }
}

/// Marks a value that comes from the photos and that the person has not changed.
struct SuggestionMark: View {
    var body: some View {
        Image(systemName: "sparkles")
            .font(.footnote)
            .foregroundStyle(.tint)
            .accessibilityLabel(Text(.Camera.suggested))
    }
}

extension EnvironmentValues {
    /// Whether the value of a field is a suggestion. The row shows it next to the name.
    @Entry var isSuggested = false
}

extension View {
    /// Gives a field its name for VoiceOver, which also says whether the value is a suggestion.
    func fieldName(_ name: String) -> some View { modifier(SpokenName(name: name)) }
}

private struct SpokenName: ViewModifier {
    @Environment(\.isSuggested) private var isSuggested
    let name: String

    func body(content: Content) -> some View {
        content.accessibilityLabel(
            Text(verbatim: isSuggested ? "\(name), \(String(localized: .Camera.suggested))" : name)
        )
    }
}
