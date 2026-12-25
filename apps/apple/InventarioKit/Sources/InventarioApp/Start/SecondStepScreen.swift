import SwiftUI

/// Asks for the code of the second step.
struct SecondStepScreen: View {
    private enum Field {
        case code, backupCode
    }

    @Environment(\.verticalSizeClass) private var height
    @FocusState private var focus: Field?
    @Bindable private var model: SignInModel

    init(_ model: SignInModel) {
        self.model = model
    }

    var body: some View {
        StartPage {
            ActionForm(error: model.failure?.text, focus: focus) {
                if !isLow { PageHeader(.Start.mfaTitle) }
                Section {
                    code
                    if let failure = model.failure { ErrorRow(failure.text) }
                    Button(model.isBackup ? .Start.useAuthenticator : .Start.useBackup) { model.isBackup.toggle() }
                        .disabled(model.isBusy)
                        .listRowBackground(Color.brandSurface)
                        .accessibilityIdentifier("switch-code")
                }
            } action: {
                MainButton(.Start.verify, isBusy: model.isBusy, action: model.verify)
                    .disabled(!model.canVerify && !model.isBusy)
            }
        }
        .navigationTitle(isLow ? Text(.Start.mfaTitle) : Text(verbatim: ""))
        .navigationBarTitleDisplayMode(.inline)
        .navigationBarBackButtonHidden()
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button(.Common.cancel, role: .cancel, action: model.cancelSecondStep)
                    .disabled(model.isBusy)
                    .accessibilityIdentifier("cancel")
            }
        }
        .onChange(of: field, initial: true) { focus = field }
        .onChange(of: model.isBusy) { focus = field }
    }

    private var code: some View {
        FieldRow(
            model.isBackup ? .Start.backupCode : .Start.code, text: $model.code, focus: $focus, field
        )
        .font(.title2.monospaced())
        .keyboardType(model.isBackup ? .asciiCapable : digits)
        .textContentType(model.isBackup ? nil : .oneTimeCode)
        .textInputAutocapitalization(.never)
        .autocorrectionDisabled()
        .submitLabel(.go)
        .onSubmit(model.verify)
        .accessibilityIdentifier("code")
        // A field on the screen does not change its keyboard, so each kind of code has a field of its own.
        .id(model.isBackup)
    }

    /// On an iPhone in landscape the title is in the navigation bar. In the form it would slide below "Cancel".
    private var isLow: Bool { height == .compact }

    private var field: Field { model.isBackup ? .backupCode : .code }

    /// On an iPad the number pad floats above the page, and the first tap outside only closes it.
    private var digits: UIKeyboardType {
        UIDevice.current.userInterfaceIdiom == .pad ? .numbersAndPunctuation : .numberPad
    }
}
