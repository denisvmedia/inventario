import InventarioCore
import SwiftUI

/// One button for each provider, as the rows of a form.
struct ProviderButtons: View {
    let providers: [SignInProvider]
    let isBusy: Bool
    let failure: Failure?
    let signIn: (SignInProvider) -> Void

    var body: some View {
        ForEach(providers) { provider in
            Button { signIn(provider) } label: {
                Text(.Start.ssoContinue(provider.label))
                    .fontWeight(.semibold)
                    .multilineTextAlignment(.center)
            }
            .buttonStyle(.bordered)
            // Without a color of its own it looks like the main button when that is disabled.
            .tint(.accentColor)
            .buttonSizing(.flexible)
            .controlSize(.large)
            .disabled(isBusy)
            .accessibilityIdentifier("provider-\(provider.id)")
        }
        .listRowBackground(Color.clear)
        .listRowInsets(EdgeInsets(top: 4, leading: 0, bottom: 4, trailing: 0))
        .listRowSeparator(.hidden)
        // There is no card that it could be a part of.
        if let failure { ErrorRow(failure.text).listRowBackground(Color.clear) }
    }
}

/// How far a sign-in with a provider is, as rows of a form.
struct ProviderProgress: View {
    let step: SignInModel.ProviderStep
    let cancel: () -> Void

    var body: some View {
        switch step {
        case .inBrowser:
            Text(.Start.ssoWaiting)
                .listRowBackground(Color.brandSurface)
            Button(.Common.cancel, role: .cancel, action: cancel)
                .listRowBackground(Color.brandSurface)
                .accessibilityIdentifier("cancel")
        case .finishing:
            HStack(spacing: 12) {
                ProgressView()
                Text(.Start.ssoExchanging)
            }
            .accessibilityElement(children: .combine)
            .listRowBackground(Color.brandSurface)
            .onAppear(perform: LocalizedStringResource.Start.ssoExchanging.announce)
        }
    }
}
