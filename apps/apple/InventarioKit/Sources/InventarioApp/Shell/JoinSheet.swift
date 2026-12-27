import InventarioCore
import SwiftUI

/// Finds out what the text in the form for an invitation leads to.
@Observable
final class InvitationSearch {
    enum Result: Equatable {
        /// Nothing to say: the field is empty, or the person is still typing.
        case none
        case searching
        case found(token: String, name: String)
        /// The invitation has expired, or somebody has used it.
        case spent
        /// No invitation of this server.
        case wrongLink
        case failed(Failure)
    }

    /// The time after the last letter until the server is asked.
    static let pause = Duration.milliseconds(200)
    /// The time until a text that is no invitation counts as wrong.
    static let patience = Duration.milliseconds(800)

    private(set) var result = Result.none
    private let service: any InventoryService
    private let endpoint: Endpoint
    private let clock: any Clock<Duration>

    init(_ service: any InventoryService, endpoint: Endpoint, clock: any Clock<Duration> = ContinuousClock()) {
        self.service = service
        self.endpoint = endpoint
        self.clock = clock
    }

    /// Runs for one text. The caller cancels it when the text changes.
    func look(at text: String) async {
        result = .none
        guard text.contains(where: { !$0.isWhitespace }) else { return }
        guard (try? await clock.sleep(for: Self.pause)) != nil else { return }
        guard let token = endpoint.invitation(text) else {
            // A text that is being typed is not wrong yet.
            if (try? await clock.sleep(for: Self.patience)) != nil { result = .wrongLink }
            return
        }
        result = .searching
        do {
            let invitation = try await service.invitation(token)
            guard !Task.isCancelled else { return }
            result = invitation.isOpen ? .found(token: token, name: invitation.name) : .spent
        } catch {
            guard !Task.isCancelled, let failure = error as? Failure else { return }
            result = failure == .missing ? .wrongLink : .failed(failure)
        }
    }

    /// The token of an invitation that can be accepted.
    var token: String? { if case .found(let token, _) = result { token } else { nil } }

    var error: LocalizedStringResource? {
        switch result {
        case .none, .searching, .found: nil
        case .spent: .Shell.inviteSpent
        case .wrongLink: .Common.inviteLinkError
        case .failed(let failure): failure.text
        }
    }
}

struct JoinSheet: View {
    private enum Field {
        case link
    }

    private static let longestLink = 500

    @Environment(\.dismiss) private var dismiss
    @FocusState private var focus: Field?
    @State private var link = ""
    /// Goes up when the person tries again.
    @State private var attempt = 0
    @State private var search: InvitationSearch
    @State private var submission = Submission()
    private let service: any InventoryService
    private let onJoined: () -> Void

    init(_ service: any InventoryService, endpoint: Endpoint, onJoined: @escaping () -> Void) {
        self.service = service
        self.onJoined = onJoined
        _search = State(initialValue: InvitationSearch(service, endpoint: endpoint))
    }

    var body: some View {
        SheetPage(
            title: .Shell.joinInventory, isBusy: submission.isBusy, isEdited: !link.isEmpty, error: error, focus: focus
        ) {
            Section {
                FieldRow(.Common.inviteLink, text: shortLink, focus: $focus, .link)
                    .keyboardType(.URL)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .submitLabel(.join)
                    .onSubmit(join)
                    .accessibilityIdentifier("invitation")
                if let error { ErrorRow(error) }
                if case .failed = search.result {
                    Button(.Common.retry) { attempt += 1 }
                        .accessibilityIdentifier("retry")
                        .listRowBackground(Color.brandSurface)
                }
                if case .found(_, let name) = search.result { NoticeRow(.Shell.inviteTo(name)) }
                if search.result == .searching { ProgressLine().listRowBackground(Color.brandSurface) }
            }
        } action: {
            MainButton(.Shell.join, isBusy: submission.isBusy, action: join)
                .disabled(search.token == nil && !submission.isBusy)
        }
        .onAppear { focus = .link }
        .onChange(of: link) { submission.reset() }
        .task(id: [link, String(attempt)]) { await search.look(at: link) }
    }

    private var shortLink: Binding<String> {
        Binding { link } set: { link = $0.cut(to: Self.longestLink) }
    }

    private var error: LocalizedStringResource? { submission.failure?.text ?? search.error }

    private func join() {
        guard let token = search.token else { return }
        submission.run { [service] in
            _ = try await service.accept(invitation: token)
        } onSuccess: {
            dismiss()
            onJoined()
        }
    }
}
