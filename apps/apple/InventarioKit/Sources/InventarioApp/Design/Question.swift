import InventarioCore
import SwiftUI

/// Something that is asked before it is done, because it cannot be taken back.
struct Question {
    let title: LocalizedStringResource
    let text: String
    let button: LocalizedStringResource
    let action: () async throws -> Void
}

extension View {
    /// Asks `question` over the window, does what it is about, and says why that did not work.
    func asks(_ question: Binding<Question?>, with submission: Submission) -> some View {
        modifier(QuestionAlert(question: question, submission: submission))
    }
}

private struct QuestionAlert: ViewModifier {
    @Binding var question: Question?
    let submission: Submission

    func body(content: Content) -> some View {
        content
            .alert(
                Text(question?.title ?? ""),
                isPresented: Binding { question != nil } set: { if !$0 { question = nil } }, presenting: question
            ) { question in
                Button(question.button, role: .destructive) { submission.run(question.action) { _ in } }
                    .accessibilityIdentifier("confirm")
                Button(.Common.cancel, role: .cancel) {}
            } message: { question in
                Text(verbatim: question.text)
            }
            .alert(
                Text(submission.failure?.text ?? .Common.errorUnexpected),
                isPresented: Binding { submission.failure != nil } set: { if !$0 { submission.reset() } }
            ) {
                Button(.Common.close, role: .cancel) {}
            }
    }
}
