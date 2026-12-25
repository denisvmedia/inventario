import InventarioCore
import SwiftUI

/// The second step of the sign-in.
struct TwoStepScreen: View {
    private enum Sheet: Identifiable {
        case newCodes, off

        var id: Self { self }
    }

    @State private var model: TwoStepModel
    @State private var sheet: Sheet?
    private let workspace: Workspace

    init(_ workspace: Workspace) {
        self.workspace = workspace
        _model = State(initialValue: TwoStepModel(workspace.connection))
    }

    var body: some View {
        content
            .navigationTitle(Text(.Account.twoStep))
            .navigationBarTitleDisplayMode(.inline)
            // A swipe back would lose the codes, and the server does not show them again.
            .navigationBarBackButtonHidden(model.hasCodes)
            .task(id: workspace.version) {
                await model.load()
                if case .failed(let failure) = model.stage { workspace.missed(failure) }
            }
            .sheet(item: $sheet) { sheet in
                switch sheet {
                case .newCodes: NewCodesSheet(model: model)
                case .off: TurnOffSheet(model: model)
                }
            }
    }

    @ViewBuilder private var content: some View {
        switch model.stage {
        case .setup(let setup): SetupForm(model: model, setup: setup)
        case .codes(let codes): BackupCodesPage(codes: codes) { Task { await model.finish() } }
        case .loading, .failed, .status: overview
        }
    }

    private var overview: some View {
        List {
            state.listRowBackground(Color.brandSurface)
        }
        .pageList(.Account.twoStep)
        .refreshable { await model.load() }
    }

    @ViewBuilder private var state: some View {
        switch model.stage {
        case .status(let status):
            Section {
                Label {
                    Text(status.title)
                } icon: {
                    Image(systemName: status == .off ? "lock.open" : "checkmark.shield").foregroundStyle(.tint)
                }
                .labelStyle(.row)
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier("two-step-state")
            } footer: {
                Text(.Account.twoStepIntro).foregroundStyle(.brandMuted)
            }
            Section {
                actions(status)
                if let failure = model.submission.failure { ErrorText(failure.text) }
            }
        case .failed(let failure):
            FailureRow(failure) { Task { await model.load() } }
        default:
            ProgressLine()
        }
    }

    @ViewBuilder private func actions(_ status: TwoStepStatus) -> some View {
        switch status {
        case .off:
            Button(action: model.setUp) {
                HStack {
                    Text(.Account.setUp).frame(maxWidth: .infinity, alignment: .leading)
                    if model.submission.isBusy { ProgressView() }
                }
            }
            .disabled(model.submission.isBusy)
            .accessibilityIdentifier("set-up")
        case .active:
            Button(.Account.newBackupCodes) { sheet = .newCodes }
                .accessibilityIdentifier("new-codes")
            Button(.Account.turnOff, role: .destructive) { sheet = .off }
                .accessibilityIdentifier("turn-off")
        }
    }
}

/// The ways to get the account into an authenticator app, and the field for its first code.
private struct SetupForm: View {
    private enum Field {
        case code
    }

    @Environment(\.openURL) private var openURL
    @FocusState private var focus: Field?
    @State private var hasNoApp = false
    @Bindable var model: TwoStepModel
    let setup: TwoStepSetup

    var body: some View {
        ActionForm(error: model.submission.failure?.text, focus: focus) {
            Section {
                Text(.Account.twoStepScan).listRowBackground(Color.brandSurface)
                Button(.Account.openAuthenticator) { openURL(setup.address) { hasNoApp = !$0 } }
                    .listRowBackground(Color.brandSurface)
                    .accessibilityIdentifier("open-authenticator")
                if hasNoApp { ErrorText(.Account.noAuthenticator).listRowBackground(Color.brandSurface) }
                QRCode(text: setup.address.absoluteString)
                    .frame(maxWidth: .infinity)
                    .hiddenInAppSwitcher()
                    .listRowBackground(Color.brandSurface)
                SecretRow(name: .Account.setupKey, secret: setup.key)
            }
            Section {
                CodeRow(name: .Account.verificationCode, code: $model.code, focus: $focus, id: .code)
                if let failure = model.submission.failure { ErrorRow(failure.text) }
            }
        } action: {
            MainButton(.Account.turnOn, isBusy: model.submission.isBusy, action: model.turnOn)
                .disabled(!model.canTurnOn && !model.submission.isBusy)
        }
        .formPage()
    }
}

/// The codes, which nobody can see again.
private struct BackupCodesPage: View {
    let codes: BackupCodes
    let done: () -> Void

    var body: some View {
        ActionForm(error: nil, focus: Int?.none) {
            Section {
                Text(verbatim: codes.text)
                    .font(.title3.monospaced())
                    .lineSpacing(8)
                    .textSelection(.enabled)
                    .privacySensitive()
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.vertical, 8)
                    .hiddenInAppSwitcher()
                    .accessibilityIdentifier("backup-codes")
                ShareLink(.Account.share, item: codes.text)
                    .accessibilityIdentifier("share-codes")
            } header: {
                SectionName(.Account.backupCodes)
            } footer: {
                Text(.Account.backupCodesHint).foregroundStyle(.brandMuted)
            }
            .listRowBackground(Color.brandSurface)
        } action: {
            MainButton(.Account.codesSaved, isBusy: false, action: done)
        }
        .formPage()
    }
}

/// Asks for a code before the old backup codes stop working.
private struct NewCodesSheet: View {
    private enum Field {
        case code
    }

    @Environment(\.dismiss) private var dismiss
    @FocusState private var focus: Field?
    @State private var code = ""
    @State private var submission = Submission()
    let model: TwoStepModel

    var body: some View {
        SheetPage(
            title: .Account.newBackupCodes, isBusy: submission.isBusy, isEdited: false,
            error: submission.failure?.text, focus: focus
        ) {
            Section { NoticeRow(.Account.newBackupCodesHint) }
            Section {
                CodeRow(name: .Account.verificationCode, code: $code.digits, focus: $focus, id: .code)
                if let failure = submission.failure { ErrorRow(failure.text) }
            }
        } action: {
            MainButton(.Shell.create, isBusy: submission.isBusy, action: create)
                .disabled(code.count < SignInModel.codeLength && !submission.isBusy)
        }
        .onAppear { focus = .code }
        .onChange(of: code, submission.reset)
    }

    private func create() {
        submission.run { [model, code] in
            try await model.newBackupCodes(code: Secret(code))
        } onSuccess: {
            dismiss()
        }
    }
}

/// Asks for both steps before the second one goes away.
private struct TurnOffSheet: View {
    private enum Field {
        case password, code
    }

    @Environment(\.dismiss) private var dismiss
    @FocusState private var focus: Field?
    @State private var password = ""
    @State private var code = ""
    @State private var submission = Submission()
    let model: TwoStepModel

    var body: some View {
        SheetPage(
            title: .Account.turnOff, isBusy: submission.isBusy, isEdited: !password.isEmpty,
            error: submission.failure?.text, focus: focus
        ) {
            Section {
                PasswordRow($password, focus: $focus, .password, next: .code).textContentType(.password)
                CodeRow(name: .Account.verificationCode, code: $code.digits, focus: $focus, id: .code)
                if let failure = submission.failure { ErrorRow(failure.text) }
            }
        } action: {
            MainButton(.Account.turnOff, isBusy: submission.isBusy, action: turnOff)
                .disabled((password.isEmpty || code.count < SignInModel.codeLength) && !submission.isBusy)
        }
        .onAppear { focus = .password }
        .onChange(of: [password, code]) { submission.reset() }
    }

    private func turnOff() {
        submission.run { [model, password, code] in
            try await model.turnOff(password: Secret(password), code: Secret(code))
        } onSuccess: {
            dismiss()
        }
    }
}

extension Binding<String> {
    /// Takes over only the digits of a code.
    var digits: Self {
        Binding { wrappedValue } set: { wrappedValue = SignInModel.digits(of: $0) }
    }
}

extension View {
    /// The place of a form on a page: in the middle of a wide window, with rows as wide as those of the lists.
    fileprivate func formPage() -> some View {
        frame(maxWidth: 680)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            .background { Color.brandBackground.ignoresSafeArea() }
    }
}
