import InventarioApp
import InventarioCore
import SwiftUI

/// The sign-in of an operator, whose account is separate from those of the inventories.
struct OperatorSignIn: View {
    @Environment(LockKeeper.self) private var lock
    private let active: Connections.Active

    init(_ active: Connections.Active) {
        self.active = active
    }

    var body: some View {
        SignInScreen(active, offersAccounts: false, texts: .operator(locked: lock.isOn)) { failure, email in
            failure == .operatorTwoStep ? CommandText(Self.setUpCommand(for: email)) : nil
        }
    }

    /// Sets up the second step. It runs on the server, because the operator cannot sign in without that step.
    static func setUpCommand(for email: String) -> String {
        "inventario backoffice mfa setup --email \(email)"
    }
}

extension SignInTexts {
    static func `operator`(locked: Bool) -> SignInTexts {
        SignInTexts(
            intro: .Start.officeSignInIntro, email: .Start.operatorEmail,
            hint: locked ? nil : .Office.staySignedInLater
        )
    }
}
