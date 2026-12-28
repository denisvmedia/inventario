import InventarioCore
import SwiftUI

/// The second step of the sign-in: whether it is on, and the ways to change that.
///
/// Every secret is in a sheet. A page goes away with a tap on its tab, and the server does not show the backup codes
/// again.
struct TwoStepScreen: View {
    private enum Sheet: Identifiable {
        case setup(TwoStepSetup), newCodes, off, password(AccountProfile)

        var id: String {
            switch self {
            case .password: "password"
            case .setup: "setup"
            case .newCodes: "codes"
            case .off: "off"
            }
        }
    }

    @Environment(Person.self) private var person
    @Environment(Banners.self) private var banners: Banners?
    @State private var loader: PageLoader<TwoStepStatus>
    /// The request for a setup. The sheets have their own.
    @State private var submission = Submission()
    @State private var sheet: Sheet?
    private let workspace: Workspace
    private let service: any TwoStepService

    init(_ workspace: Workspace) {
        self.workspace = workspace
        let service: any TwoStepService = workspace.connection
        self.service = service
        _loader = State(initialValue: PageLoader { try await service.twoStepStatus() })
    }

    var body: some View {
        AccountPage(title: .Account.twoStep, workspace: workspace, loader: loader) { status in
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
                if let failure = submission.failure { ErrorText(failure.text) }
            } footer: {
                if status != .off, withoutPassword != nil {
                    Text(.Account.turnOffNeedsPassword).foregroundStyle(.brandMuted)
                }
            }
        }
        .sheet(item: $sheet) {
            Task {
                async let status: Void = loader.load()
                await person.load()
                await status
            }
        } content: { sheet in
            switch sheet {
            case .setup(let setup): SetupSheet(service, setup: setup)
            case .newCodes: NewCodesSheet(service: service)
            case .off: TurnOffSheet(service: service)
            case .password(let profile):
                PasswordSheet(workspace.connection, profile: profile, twoStep: loader.value) {
                    banners?.show(.Account.passwordChanged)
                }
            }
        }
    }

    /// The person, if the account has no password. The server does not turn the second step off without one.
    private var withoutPassword: AccountProfile? { person.profile.flatMap { $0.hasPassword ? nil : $0 } }

    @ViewBuilder private func actions(_ status: TwoStepStatus) -> some View {
        switch status {
        case .off:
            Button {
                submission.run(service.setUpTwoStep) { sheet = .setup($0) }
            } label: {
                HStack {
                    Text(.Account.setUp).frame(maxWidth: .infinity, alignment: .leading)
                    if submission.isBusy { ProgressView() }
                }
            }
            .disabled(submission.isBusy)
            .accessibilityIdentifier("set-up")
        case .active:
            Button(.Account.newBackupCodes) { sheet = .newCodes }
                .accessibilityIdentifier("new-codes")
            if let withoutPassword {
                Button(.Account.changePassword) { sheet = .password(withoutPassword) }
                    .accessibilityIdentifier("change-password")
            } else {
                Button(.Account.turnOff, role: .destructive) { sheet = .off }
                    .accessibilityIdentifier("turn-off")
            }
        }
    }
}

/// The ways to get the account into an authenticator app, the field for its first code, and then the backup codes.
private struct SetupSheet: View {
    private enum Field {
        case code
    }

    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    @FocusState private var focus: Field?
    @State private var hasNoApp = false
    @State private var model: TwoStepSetupModel

    init(_ service: any TwoStepService, setup: TwoStepSetup) {
        _model = State(initialValue: TwoStepSetupModel(service, setup: setup))
    }

    var body: some View {
        if let codes = model.codes {
            BackupCodesPage(codes: codes)
        } else {
            form.onChange(of: model.isOnWithoutCodes) { dismiss() }
        }
    }

    private var form: some View {
        SheetPage(
            title: .Account.twoStep, isBusy: model.submission.isBusy, isEdited: !model.code.isEmpty,
            error: model.submission.failure?.accountText, focus: focus
        ) {
            Section {
                Text(.Account.twoStepScan).listRowBackground(Color.brandSurface)
                Button(.Account.openAuthenticator) { openURL(model.setup.address) { hasNoApp = !$0 } }
                    .listRowBackground(Color.brandSurface)
                    .accessibilityIdentifier("open-authenticator")
                if hasNoApp { ErrorText(.Account.noAuthenticator).listRowBackground(Color.brandSurface) }
                QRCode(text: model.setup.address.absoluteString)
                    .frame(maxWidth: .infinity)
                    .hiddenInAppSwitcher()
                    .listRowBackground(Color.brandSurface)
                SecretRow(name: .Account.setupKey, secret: model.setup.key)
            }
            Section {
                CodeRow(name: .Account.verificationCode, code: $model.code, focus: $focus, id: .code)
                if let failure = model.submission.failure { ErrorRow(failure.accountText) }
            }
        } action: {
            MainButton(.Account.turnOn, isBusy: model.submission.isBusy, action: model.turnOn)
                .disabled(!model.canTurnOn && !model.submission.isBusy)
        }
    }
}

/// The codes, which nobody can see again.
private struct BackupCodesPage: View {
    let codes: BackupCodes

    var body: some View {
        OncePage(title: .Account.backupCodes, button: .Account.codesSaved) {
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
            } footer: {
                Text(.Account.backupCodesHint).foregroundStyle(.brandMuted)
            }
            .listRowBackground(Color.brandSurface)
        }
    }
}

/// Asks for a code before the old backup codes stop working, and then shows the new ones.
private struct NewCodesSheet: View {
    private enum Field {
        case code
    }

    @FocusState private var focus: Field?
    @State private var code = ""
    @State private var codes: BackupCodes?
    @State private var submission = Submission()
    let service: any TwoStepService

    var body: some View {
        if let codes { BackupCodesPage(codes: codes) } else { form }
    }

    private var form: some View {
        SheetPage(
            title: .Account.newBackupCodes, isBusy: submission.isBusy, isEdited: false,
            error: submission.failure?.accountText, focus: focus
        ) {
            Section { NoticeRow(.Account.newBackupCodesHint) }
            Section {
                CodeRow(name: .Account.verificationCode, code: $code.digits, focus: $focus, id: .code)
                if let failure = submission.failure { ErrorRow(failure.accountText) }
            }
        } action: {
            MainButton(.Shell.create, isBusy: submission.isBusy, action: create)
                .disabled(code.count < SignInModel.codeLength && !submission.isBusy)
        }
        .onAppear { focus = .code }
        .onChange(of: code, submission.reset)
    }

    private func create() {
        submission.run { [service, code] in
            try await service.newBackupCodes(code: Secret(code))
        } onSuccess: {
            codes = $0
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
    let service: any TwoStepService

    var body: some View {
        SheetPage(
            title: .Account.turnOff, isBusy: submission.isBusy, isEdited: !password.isEmpty,
            error: submission.failure?.accountText, focus: focus
        ) {
            Section { NoticeRow(.Account.turnOffHint) }
            Section {
                PasswordRow($password, focus: $focus, .password, next: .code).textContentType(.password)
                CodeRow(name: .Account.verificationCode, code: $code, focus: $focus, id: .code, acceptsBackup: true)
                if let failure = submission.failure { ErrorRow(failure.accountText) }
            }
        } action: {
            MainButton(.Account.turnOff, isBusy: submission.isBusy, action: turnOff)
                .disabled((password.isEmpty || Secret(verificationCode: code) == nil) && !submission.isBusy)
        }
        .onAppear { focus = .password }
        .onChange(of: [password, code]) { submission.reset() }
    }

    private func turnOff() {
        guard let proof = Secret(verificationCode: code) else { return }
        submission.run { [service, password] in
            try await service.turnOffTwoStep(password: Secret(password), code: proof)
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
