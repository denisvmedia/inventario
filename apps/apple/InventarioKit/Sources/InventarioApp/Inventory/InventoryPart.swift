import Foundation
import InventarioCore

/// What the page with the settings of an inventory has, from top to bottom.
enum InventoryPart: CaseIterable {
    case details, currency, storage, delivery, recognition, collectionSet, failedJobs, sections, leave, delete

    /// The parts that somebody with this role sees. A role that this version does not know may only look.
    static func shown(to role: Role?) -> [InventoryPart] {
        allCases.filter { part in
            switch part {
            case .details, .currency, .storage, .leave: true
            case .delivery: role?.canWrite ?? false
            case .recognition, .collectionSet, .failedJobs, .sections: role?.canManagePlaces ?? false
            case .delete: role?.isOwner ?? false
            }
        }
    }
}

extension InventorySection {
    var title: LocalizedStringResource {
        switch self {
        case .warranties: .Inventory.reportWarranty
        case .maintenance: .Inventory.webMaintenance
        case .loans: .Inventory.sectionLoans
        case .upcoming: .Inventory.webUpcoming
        }
    }
}
