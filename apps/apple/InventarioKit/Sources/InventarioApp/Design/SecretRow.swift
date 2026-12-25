import SwiftUI
import UniformTypeIdentifiers

/// A secret that the person takes to another program, with a button that copies it.
struct SecretRow: View {
    @Environment(\.dynamicTypeSize) private var typeSize
    let name: LocalizedStringResource
    let secret: String

    var body: some View {
        let layout = typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8)) : AnyLayout(HStackLayout(spacing: 12))
        layout {
            VStack(alignment: .leading, spacing: 4) {
                Text(name).font(.fieldName).foregroundStyle(.brandMuted)
                // The system puts a hyphen where it breaks a word, and somebody would type it as a part of the secret.
                // It puts none at an invisible space. The clipboard must not get these spaces.
                Text(verbatim: secret.map(String.init).joined(separator: "\u{200B}"))
                    .font(.body.monospaced())
                    .privacySensitive()
                    .accessibilityLabel(Text(verbatim: secret))
                    .accessibilityIdentifier("secret")
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            CopySecretButton(secret: secret)
        }
        .padding(.vertical, 4)
        .hiddenInAppSwitcher()
        .listRowBackground(Color.brandSurface)
    }
}

private struct CopySecretButton: View {
    @State private var isCopied = false
    let secret: String

    var body: some View {
        Button {
            UIPasteboard.general.setSecret(secret)
            isCopied = true
            LocalizedStringResource.Common.copied.announce()
        } label: {
            // In a form, a label puts its symbol in a column of its own, and large text runs into it.
            HStack(spacing: 6) {
                Image(systemName: isCopied ? "checkmark" : "doc.on.doc").accessibilityHidden(true)
                Text(isCopied ? .Common.copied : .Common.copy).multilineTextAlignment(.leading)
            }
        }
        .buttonStyle(.borderless)
        .onChange(of: secret) { isCopied = false }
        .accessibilityIdentifier("copy")
    }
}

extension UIPasteboard {
    /// How long a secret stays on the clipboard.
    static let secretLifetime: TimeInterval = 5 * 60

    /// The text does not go to the other devices of the person, and it goes away by itself.
    func setSecret(_ text: String, now: Date = .now) {
        setItems(
            [[UTType.utf8PlainText.identifier: text]],
            options: [.localOnly: true, .expirationDate: now.addingTimeInterval(Self.secretLifetime)]
        )
    }
}

extension View {
    /// Leaves out a secret while the app is not in front, because the system takes a picture of the screen then.
    func hiddenInAppSwitcher() -> some View { modifier(HiddenInAppSwitcher()) }
}

private struct HiddenInAppSwitcher: ViewModifier {
    @Environment(\.scenePhase) private var scenePhase

    func body(content: Content) -> some View {
        content.opacity(scenePhase == .active ? 1 : 0)
    }
}
