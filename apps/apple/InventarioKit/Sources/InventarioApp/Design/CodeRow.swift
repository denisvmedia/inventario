import InventarioCore
import SwiftUI

extension Failure {
    /// The person is already signed in when the server refuses a code on an account page.
    var accountText: LocalizedStringResource { self == .wrongCode ? .Account.errorCodeRefused : text }
}

/// A form may accept a backup code as well as the six digits of an authenticator app.
struct CodeRow<ID: Hashable>: View {
    let name: LocalizedStringResource
    @Binding var code: String
    let focus: FocusState<ID?>.Binding
    let id: ID
    var acceptsBackup = false

    var body: some View {
        FieldRow(name, text: $code, hint: acceptsBackup ? .Account.codeOrBackup : nil, focus: focus, id)
            .keyboardType(acceptsBackup ? .asciiCapable : Self.digits)
            .textContentType(.oneTimeCode)
            .textInputAutocapitalization(.never)
            .autocorrectionDisabled()
            .accessibilityIdentifier("code")
    }

    /// On an iPad the number pad floats above the page, and the first tap outside only closes it.
    private static var digits: UIKeyboardType {
        UIDevice.current.userInterfaceIdiom == .pad ? .numbersAndPunctuation : .numberPad
    }
}
