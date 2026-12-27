import SwiftUI

/// The six digits of an authenticator app, in a form that is sent with its button.
struct CodeRow<ID: Hashable>: View {
    let name: LocalizedStringResource
    @Binding var code: String
    let focus: FocusState<ID?>.Binding
    let id: ID

    var body: some View {
        FieldRow(name, text: $code, focus: focus, id)
            .keyboardType(Self.digits)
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
