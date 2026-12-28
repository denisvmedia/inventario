import InventarioApp
import InventarioCore
import SwiftUI

/// The operator, the settings of this app and the way to sign out.
struct OperatorPage: View {
    @State private var page: AppSettings.Page?
    @State private var leaving = Submission()
    @State private var isAskedToLeave = false
    private let account: Account
    private let endpoint: Endpoint
    private let model: OperatorModel
    private let signOut: () async throws -> Void

    init(
        _ account: Account, on endpoint: Endpoint, model: OperatorModel, signOut: @escaping () async throws -> Void
    ) {
        self.account = account
        self.endpoint = endpoint
        self.model = model
        self.signOut = signOut
    }

    var body: some View {
        List {
            Group {
                Section {
                    person
                    OperatorFacts(model)
                }
                AppSettings(server: endpoint, guide: .admin) { page = $0 }
                    .disabled(leaving.isBusy)
                Section {
                    signOutRow
                    if let failure = leaving.failure { ErrorText(failure.text) }
                }
            }
            .listRowBackground(Color.brandSurface)
        }
        .navigationTitle(Text(.Office.settings))
        .navigationDestination(item: $page) {
            switch $0 {
            case .lock: AppLockPage()
            case .about: AboutView()
            }
        }
        .readableRows()
        .scrollContentBackground(.hidden)
        .pageBackground()
        .onChange(of: leaving.failure) { leaving.failure?.text.announce() }
        .alert(Text(.Shared.signOut), isPresented: $isAskedToLeave) {
            Button(.Shared.cancel, role: .cancel) {}
            Button(.Shared.signOut, role: .destructive) { leaving.run(signOut) {} }
        } message: {
            Text(.Office.signOutConfirmation)
        }
    }

    private var person: some View {
        HStack(spacing: 16) {
            InitialsBadge(account: account, size: 56)
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: account.displayName).font(.headline)
                if account.displayName != account.email {
                    Text(verbatim: account.email).foregroundStyle(.brandMuted)
                }
            }
        }
        .padding(.vertical, 4)
        // The line below starts where the others do, and not at the name.
        .alignmentGuide(.listRowSeparatorLeading) { _ in 0 }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("operator")
    }

    private var signOutRow: some View {
        // The row stays enabled during the request, because VoiceOver would lose its place.
        Button(role: .destructive) {
            if !leaving.isBusy { isAskedToLeave = true }
        } label: {
            HStack {
                Text(.Shared.signOut).foregroundStyle(.brandDanger)
                Spacer()
                if leaving.isBusy { ProgressView() }
            }
        }
        .accessibilityIdentifier("sign-out")
    }
}
