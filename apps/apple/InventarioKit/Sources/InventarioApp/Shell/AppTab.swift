import SwiftUI

/// The five parts of an inventory. Each has a path of its own.
nonisolated enum AppTab: String, CaseIterable, Codable, Identifiable, Sendable {
    case items, places, activity, files, inbox

    var id: Self { self }

    var title: LocalizedStringResource {
        switch self {
        case .items: .Shell.items
        case .places: .Shell.places
        case .activity: .Shell.activity
        case .files: .Shell.files
        case .inbox: .Shell.inbox
        }
    }

    var symbol: String {
        switch self {
        case .items: "shippingbox"
        case .places: "house"
        case .activity: "clock"
        case .files: "folder"
        case .inbox: "tray"
        }
    }
}

extension AppTab {
    /// About how wide the row with the tabs is on an iPad, in the language and the text size of the person. SwiftUI
    /// does not tell it. A row that would be wider scrolls.
    @MainActor static var rowWidth: CGFloat {
        let font = UIFont.preferredFont(forTextStyle: .body)
        let titles = allCases.map { String(localized: $0.title).size(withAttributes: [.font: font]).width }
        return min(titles.reduce(80) { $0 + $1 + 32 }, 600)
    }
}
