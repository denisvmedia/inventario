import SwiftUI

/// Whether the app is light or dark. The device keeps the choice, also for the next account.
nonisolated enum AppTheme: String, CaseIterable, Identifiable, Sendable {
    case system, light, dark

    static let key = "theme"

    var id: Self { self }

    /// Nil follows the device.
    var colorScheme: ColorScheme? {
        switch self {
        case .system: nil
        case .light: .light
        case .dark: .dark
        }
    }

    var title: LocalizedStringResource {
        switch self {
        case .system: .Settings.themeSystem
        case .light: .Settings.themeLight
        case .dark: .Settings.themeDark
        }
    }
}

extension View {
    /// Shows the whole app as the person has chosen in the settings. It belongs to the root view of an app.
    public func chosenTheme() -> some View { modifier(ChosenTheme()) }
}

private struct ChosenTheme: ViewModifier {
    @AppStorage(AppTheme.key) private var theme = AppTheme.system

    func body(content: Content) -> some View {
        content.preferredColorScheme(theme.colorScheme)
    }
}
