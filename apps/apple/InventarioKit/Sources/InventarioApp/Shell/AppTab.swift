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
