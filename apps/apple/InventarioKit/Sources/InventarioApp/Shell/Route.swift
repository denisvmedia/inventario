import Foundation
import InventarioCore

/// Every page of an open inventory below the five tabs, with all that the page needs to open. `RouteView` has the
/// screen of each.
///
/// The device keeps the path of each tab as JSON, so a route has ids and no loaded data. When a case changes its form,
/// a saved path no longer fits, and the app starts at the root of its tabs.
nonisolated enum Route: Hashable, Codable, Sendable {
    // Items
    /// The items that a query finds. `query` has the parameters of the item list as the server reads them.
    case items(query: String)
    case item(id: String)
    case history(item: String)
    case newItem(NewItem)
    case editItem(id: String)
    case draft(id: String)
    /// Opens the camera and then a new item with the pictures. `area` is the one that it was started from.
    case scan(area: String?)
    /// The items that one scan of several things has found.
    case batch(id: String)

    // Places and files
    case place(PlaceKind, id: String)
    /// `item` is the item that the files belong to, if there is one.
    case viewer(files: [Attachment], start: Int, item: String?)

    // Paper
    case labels(LabelTarget)
    case insurance(InsuranceScope)
    case reports

    // Settings of the inventory
    case inventory, members, storage, failedJobs, collectionSet, notifications, recognition, currency, delivery
    case tags, sellers, itemTypes, customFields, savedViews
    case trash, backups
    case backup(id: String)

    // Settings of the person and of the app
    case settings, account, twoStep, devices, signInHistory, accessTokens, connectedAccounts, personalExport
    case appLock, about
}

/// What a new item starts with.
nonisolated struct NewItem: Hashable, Codable, Sendable {
    /// The name of the draft on the device. A form that comes back after a restart finds what was in it.
    var id = UUID()
    /// The area that it was started from.
    var area: String?
    /// What the person has picked in the camera. The form finds the photos of the camera itself.
    var files = Handover()
}

/// Files that go from one screen to the next one. They are no part of the route: a restart cannot bring them back.
nonisolated struct Handover: Hashable, Codable, Sendable {
    let files: [PickedFile]

    init(_ files: [PickedFile] = []) { self.files = files }

    init(from decoder: any Decoder) { files = [] }

    func encode(to encoder: any Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encodeNil()
    }

    static func == (left: Handover, right: Handover) -> Bool { true }

    func hash(into hasher: inout Hasher) {}
}

/// What gets a label.
nonisolated enum LabelTarget: Hashable, Codable, Sendable {
    case items([String])
    case areas([String])
}

/// What an insurance report is about.
nonisolated enum InsuranceScope: Hashable, Codable, Sendable {
    case inventory
    case location(String)
    case items([String])
}

nonisolated extension Route {
    enum Presentation {
        /// The next page of the tab.
        case page
        /// A form on top of the page, with buttons to close and to save.
        case sheet
        /// Pictures over the whole window.
        case cover
    }

    var presentation: Presentation {
        switch self {
        case .newItem, .editItem, .draft: .sheet
        case .viewer, .scan: .cover
        default: .page
        }
    }

    /// Whether the page is an item list, which stays next to an item that opens from it on a wide window.
    var isItemList: Bool { if case .items = self { true } else { false } }
    var isItem: Bool { if case .item = self { true } else { false } }
    /// Whether the page is about files that the server has scanned.
    var isReview: Bool { if case .batch = self { true } else { false } }
}
