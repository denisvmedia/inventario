import InventarioCore
import SwiftUI

/// The settings of the app itself, as a section of a list. Both apps have them, so nothing here knows an inventory.
public struct AppSettings: View {
    /// The pages that the rows open.
    public enum Page {
        case lock, about
    }

    @Environment(VisitSettings.self) private var visit: VisitSettings?
    @AppStorage(AppTheme.key) private var theme = AppTheme.system
    @Environment(\.changeServer) private var changeServer
    @Environment(\.openURL) private var openURL
    @Environment(LockKeeper.self) private var lock: LockKeeper?
    /// Whether no app could open the privacy policy.
    @State private var hasLinkFailed = false
    private let server: Endpoint?
    private let guide: GuidePage
    private let feedback: (() -> Void)?
    private let open: (Page) -> Void

    /// `server` is nil where the person cannot change it, and `feedback` where nobody would get it.
    public init(
        server: Endpoint?, guide: GuidePage, feedback: (() -> Void)? = nil, open: @escaping (Page) -> Void
    ) {
        self.server = server
        self.guide = guide
        self.feedback = feedback
        self.open = open
    }

    public var body: some View {
        Section {
            PageRow(.Settings.appLock, hint: lock?.summary ?? .Settings.lockSummaryOff, symbol: "lock") { open(.lock) }
                .accessibilityIdentifier("app-lock")
            themes
            PageRow(.Settings.language, detail: language, symbol: "globe", hasPage: false, action: openLanguage)
                .accessibilityIdentifier("language")
            if let server {
                PageRow(
                    .Settings.server, detail: Text(verbatim: server.label), symbol: "server.rack", hasPage: false,
                    action: changeServer.callAsFunction
                )
                .accessibilityIdentifier("change-server")
            }
            PageRow(.Settings.privacy, symbol: "hand.raised", hasPage: false, action: openPrivacy)
                .accessibilityIdentifier("privacy")
            if hasLinkFailed { ErrorText(.Settings.errorOpenLink) }
            if let feedback {
                PageRow(
                    .Settings.feedback, detail: Text(.Settings.feedbackHint), symbol: "envelope", hasPage: false,
                    action: feedback
                )
                .accessibilityIdentifier("feedback")
            }
            PageRow(
                .About.aboutAndLicenses, detail: Text(.About.appVersion(AppInfo.current.version)), symbol: "info.circle"
            ) {
                open(.about)
            }
            .accessibilityIdentifier("about")
        } header: {
            SectionName(.Settings.settingsApp)
        }
        .listRowBackground(Color.brandSurface)
    }

    private var themes: some View {
        Picker(selection: visit.map { Bindable($0).theme } ?? $theme) {
            ForEach(AppTheme.allCases) { Text($0.title) }
        } label: {
            Label { Text(.Settings.theme) } icon: {
                Image(systemName: "circle.lefthalf.filled").foregroundStyle(Color.accentColor)
            }
            .labelStyle(.row)
        }
        .tint(.brandMuted)
        .accessibilityIdentifier("theme")
    }

    /// The language that the app has now, in that language.
    private var language: Text? {
        let locale = Locale(identifier: Bundle.main.preferredLocalizations.first ?? "en")
        guard let code = locale.language.languageCode?.identifier else { return nil }
        return locale.localizedString(forLanguageCode: code).map { Text(verbatim: $0.capitalized(with: locale)) }
    }

    /// The system keeps the language of each app, on the page of the app in its settings.
    private func openLanguage() {
        if let settings = URL(string: UIApplication.openSettingsURLString) { openURL(settings) }
    }

    private func openPrivacy() {
        guard let page = guide.privacy else { return }
        openURL(page) { hasLinkFailed = !$0 }
    }
}
