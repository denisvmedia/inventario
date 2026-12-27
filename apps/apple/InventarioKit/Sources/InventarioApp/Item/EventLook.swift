import Foundation
import InventarioCore

/// How a change looks in the history of an item.
extension ItemEvent {
    var label: LocalizedStringResource {
        switch kind {
        case .created: .Item.eventCreated
        case .updated, nil: .Item.eventUpdated
        case .statusChanged: .Item.eventStatus
        case .moved: .Item.eventMoved
        case .priceChanged: .Item.eventPrice
        case .coverChanged: .Item.eventCover
        case .lentOut: .Item.eventLent
        case .returned: .Item.eventReturned
        case .loanUpdated: .Item.eventLoanUpdated
        case .loanReminderSent: .Item.eventLoanReminder
        case .sentForService: .Item.eventService
        case .backFromService: .Item.eventServiceBack
        case .serviceUpdated: .Item.eventServiceUpdated
        case .deleted: .Item.eventDeleted
        case .restored: .Item.eventRestored
        case .groupMoved: .Item.eventGroupMoved
        }
    }

    /// The name of a system symbol.
    var symbol: String {
        switch kind {
        case .created: "plus.circle"
        case .updated: "pencil"
        case .statusChanged: "arrow.left.arrow.right"
        case .moved: "mappin.and.ellipse"
        case .priceChanged: "banknote"
        case .coverChanged: "photo"
        case .lentOut, .loanUpdated: "person"
        case .returned, .backFromService: "checkmark.circle"
        case .loanReminderSent: "bell"
        case .sentForService, .serviceUpdated: "wrench.adjustable"
        case .deleted: "trash"
        case .restored: "arrow.uturn.backward"
        case .groupMoved: "arrow.right.square"
        case nil: "info.circle"
        }
    }

    /// What exactly has changed, as far as the kind has something to say.
    func detail(in workspace: Workspace) -> String {
        switch kind {
        case .statusChanged:
            return change { $0.status.map { String(localized: $0.label) } }
        case .moved:
            return change { state in
                state.area.flatMap(workspace.name(ofArea:)) ?? String(localized: .Items.unassigned)
            }
        case .priceChanged:
            return change { $0.prices.current?.price(in: workspace.inventory.currency) }
        case .lentOut, .returned, .loanUpdated:
            return (after ?? before)?.borrower ?? ""
        case .sentForService, .backFromService, .serviceUpdated:
            return (after ?? before)?.provider ?? ""
        case .created, .updated, .coverChanged, .loanReminderSent, .deleted, .restored, .groupMoved, nil:
            return note
        }
    }

    /// When it was, and who has done it.
    var line: String {
        let when = moment?.formatted(Date.FormatStyle(date: .abbreviated, time: .shortened))
        return [when ?? "", actor].filter { !$0.isBlank }.joined(separator: " · ")
    }

    private func change(_ text: (State) -> String?) -> String {
        [before, after].compactMap { $0.flatMap(text) }.joined(separator: " → ")
    }
}
