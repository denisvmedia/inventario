import InventarioCore
import SwiftUI

/// Asks before another account signs in, because the files that still wait for the last one are deleted then.
@Observable
final class OtherAccount {
    struct Question {
        /// How many files there are.
        let files: Int
        fileprivate let answer: AsyncStream<Bool>.Continuation
    }

    private(set) var question: Question?

    /// Whether the account may sign in. The question goes away when the task is canceled, and then the answer is no.
    func admits(_ next: DataOwner, _ uploads: Uploads) async -> Bool {
        let files = await uploads.lost(to: next)
        guard files > 0 else { return true }
        let (answers, answer) = AsyncStream.makeStream(of: Bool.self)
        question = Question(files: files, answer: answer)
        defer { question = nil }
        for await answer in answers { return answer }
        return false
    }

    func answer(_ signsIn: Bool) {
        question?.answer.yield(signsIn)
    }
}

/// Shows the question over the sign-in.
struct OtherAccountQuestion: ViewModifier {
    @Environment(\.isCovered) private var isCovered
    let asker: OtherAccount

    func body(content: Content) -> some View {
        content
            .alert(
                Text(.Uploads.otherAccountTitle),
                // The buttons decide, not the disappearance. Behind the screen for the server nothing can be asked.
                isPresented: Binding { asker.question != nil && !isCovered } set: { _ in },
                presenting: asker.question
            ) { _ in
                Button(.Uploads.otherAccountAction, role: .destructive) { asker.answer(true) }
                    .accessibilityIdentifier("confirm-other-account")
                Button(.Common.cancel, role: .cancel) { asker.answer(false) }
            } message: { question in
                Text(
                    verbatim: String(localized: .Uploads.otherAccountBefore) + " "
                        + String(localized: .Uploads.otherAccountFiles(question.files))
                )
            }
    }
}
