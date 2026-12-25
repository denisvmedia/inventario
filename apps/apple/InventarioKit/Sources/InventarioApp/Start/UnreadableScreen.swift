import SwiftUI

/// The app cannot read which server it has used. Most often a later attempt succeeds, so nothing is forgotten before
/// the person has asked for it.
struct UnreadableScreen: View {
    @State private var isAsking = false
    /// Both return whether they have succeeded. The view goes away then.
    let retry: () async -> Bool
    let startOver: () async -> Bool

    var body: some View {
        ScrollView {
            ContentUnavailableView {
                Label(.Start.restoreFailed, systemImage: "exclamationmark.circle")
            } description: {
                Text(.Start.restoreFailedHint).foregroundStyle(.brandMuted)
            } actions: {
                Group {
                    Button { attempt(retry) } label: { Text(.Common.retry).foregroundStyle(.brandOnAccent) }
                        .buttonStyle(.borderedProminent)
                        .accessibilityIdentifier("retry")
                    Button(.Start.startOver) { isAsking = true }
                        .buttonStyle(.borderless)
                        .accessibilityIdentifier("start-over")
                }
                .controlSize(.large)
            }
            .frame(maxWidth: 480)
            .frame(maxWidth: .infinity)
        }
        .defaultScrollAnchor(.center, for: .alignment)
        .scrollBounceBehavior(.basedOnSize)
        .alert(Text(.Start.startOver), isPresented: $isAsking) {
            Button(.Common.cancel, role: .cancel) {}
            Button(.Start.startOver, role: .destructive) { attempt(startOver) }
        } message: {
            Text(.Start.startOverWarning)
        }
        .onAppear(perform: LocalizedStringResource.Start.restoreFailed.announce)
    }

    /// Nothing changes on the screen when it fails again, so VoiceOver says it.
    private func attempt(_ work: @escaping () async -> Bool) {
        Task {
            if await !work() { LocalizedStringResource.Start.restoreFailed.announce() }
        }
    }
}
