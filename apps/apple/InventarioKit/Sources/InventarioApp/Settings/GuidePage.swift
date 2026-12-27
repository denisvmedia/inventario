import Foundation

/// The page of the user guide about an app.
public nonisolated enum GuidePage: String, Sendable {
    case inventory = "ios"
    case admin = "ios-admin"

    /// The part about the privacy, in the language that the app has now.
    public var privacy: URL? { privacy(in: Bundle.main.preferredLocalizations.first) }

    /// The guide has the languages of the app. The English pages have no language in their address.
    func privacy(in language: String?) -> URL? {
        let folder = language.flatMap { ["cs", "ru"].contains($0) ? "\($0)/" : nil } ?? ""
        return URL(string: "https://denisvmedia.github.io/inventario/edge/\(folder)\(rawValue)/#privacy")
    }
}
