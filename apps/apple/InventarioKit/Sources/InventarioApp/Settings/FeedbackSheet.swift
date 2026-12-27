import InventarioCore
import SwiftUI

protocol FeedbackService: Sendable {
    func send(_ message: FeedbackMessage) async throws
}

extension Connection: FeedbackService {}

/// A message to the people who run the server.
struct FeedbackSheet: View {
    private enum Field {
        case message
    }

    /// The server knows a kind for everything else, too. Its name would say no more than the title of the form.
    private static let kinds = [
        (FeedbackKind.bug, LocalizedStringResource.Settings.feedbackBug),
        (.feature, .Settings.feedbackFeature), (.question, .Settings.feedbackQuestion)
    ]

    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var typeSize
    @FocusState private var focus: Field?
    @State private var kind = FeedbackKind.bug
    @State private var text = ""
    @State private var submission = Submission()
    private let service: any FeedbackService
    private let onSent: () -> Void

    init(_ service: any FeedbackService, onSent: @escaping () -> Void) {
        self.service = service
        self.onSent = onSent
    }

    var body: some View {
        SheetPage(
            title: .Settings.feedback, isBusy: submission.isBusy, isEdited: !text.isBlank,
            error: submission.failure?.text, focus: focus
        ) {
            Section { kinds } header: { SectionName(.Settings.feedbackType) }
                .listRowBackground(Color.brandSurface)
            Section {
                LongFieldRow(
                    .Settings.feedbackMessage, text: Binding { text } set: { text = FeedbackMessage.cut($0) },
                    focus: $focus, .message
                )
                .textInputAutocapitalization(.sentences)
                .accessibilityIdentifier("feedback-message")
                if let failure = submission.failure { ErrorRow(failure.text) }
            }
        } action: {
            MainButton(.Common.send, isBusy: submission.isBusy, action: send)
                .disabled(text.isBlank && !submission.isBusy)
        }
        .onAppear { focus = .message }
        .onChange(of: text, submission.reset)
    }

    /// A segmented control does not grow with the text.
    @ViewBuilder private var kinds: some View {
        let picker = Picker(.Settings.feedbackType, selection: $kind) {
            ForEach(Self.kinds, id: \.0) { Text($0.1) }
        }
        .labelsHidden()
        .accessibilityIdentifier("feedback-type")
        if typeSize.isAccessibilitySize { picker.pickerStyle(.inline) } else { picker.pickerStyle(.segmented) }
    }

    private func send() {
        let system = "\(UIDevice.current.systemName) \(UIDevice.current.systemVersion)"
        let message = FeedbackMessage(kind: kind, text: text, app: .current, system: system)
        submission.run { [service] in
            try await service.send(message)
        } onSuccess: {
            dismiss()
            onSent()
        }
    }
}
