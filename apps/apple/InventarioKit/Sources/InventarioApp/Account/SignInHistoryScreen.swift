import InventarioCore
import SwiftUI

/// When and where the account was used.
struct SignInHistoryScreen: View {
    @State private var loader: PageLoader<[SignInEvent]>
    private let workspace: Workspace

    init(_ workspace: Workspace) {
        self.workspace = workspace
        let service: any DeviceService = workspace.connection
        _loader = State(initialValue: PageLoader { try await service.signInHistory() })
    }

    var body: some View {
        AccountPage(title: .Account.loginHistory, workspace: workspace, loader: loader) { events in
            ForEach(events) { event in
                Label {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(event.kind.title)
                        Text(verbatim: .lines(event.time?.moment, .facts(event.device, event.address)))
                            .font(.note)
                            .foregroundStyle(.brandMuted)
                    }
                } icon: {
                    Image(systemName: event.kind.symbol)
                        .foregroundStyle(event.kind.isRefusal ? AnyShapeStyle(.brandDanger) : AnyShapeStyle(.tint))
                }
                .labelStyle(.row)
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier("sign-in")
            }
        }
    }
}

extension SignInEvent.Kind {
    var title: LocalizedStringResource {
        switch self {
        case .signedIn: .Account.signInOk
        case .wrongPassword: .Account.signInWrongPassword
        case .wrongCode: .Account.signInWrongCode
        case .codeAsked: .Account.signInCodeAsked
        case .locked: .Account.signInLocked
        case .notActive: .Account.signInBlocked
        case .emailUnconfirmed: .Account.signInEmailUnconfirmed
        case .otherOrganization: .Account.signInWrongTenant
        case .twoStepReset: .Account.twoStepReset
        case .accountConnected: .Account.accountConnected
        case .unknown: .Account.signInUnknown
        }
    }

    fileprivate var isRefusal: Bool {
        switch self {
        case .wrongPassword, .wrongCode, .locked, .notActive, .emailUnconfirmed, .otherOrganization: true
        case .signedIn, .codeAsked, .twoStepReset, .accountConnected, .unknown: false
        }
    }

    fileprivate var symbol: String {
        switch self {
        case .signedIn: "checkmark.circle"
        case .wrongPassword: "exclamationmark.circle"
        case .wrongCode: "exclamationmark.triangle"
        case .codeAsked: "ellipsis.rectangle"
        case .locked: "hourglass"
        case .notActive: "lock"
        case .emailUnconfirmed: "envelope"
        case .otherOrganization: "building.2"
        case .twoStepReset: "lock.open"
        case .accountConnected: "link"
        case .unknown: "questionmark.circle"
        }
    }
}
