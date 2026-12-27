import InventarioCore
import SwiftUI

/// The names and the symbol of a kind of record.
extension CareKind {
    var symbol: String {
        switch self {
        case .loans: "person"
        case .services: "wrench.adjustable"
        case .reminders: "bell"
        case .maintenance: "calendar.badge.checkmark"
        case .supplies: "cart"
        }
    }

    /// The button on the page of an item.
    var shortLabel: LocalizedStringResource {
        switch self {
        case .loans: .Care.lend
        case .services: .Care.toService
        case .reminders: .Care.remind
        case .maintenance: .Care.webMaintenance
        case .supplies: .Care.supplies
        }
    }

    var addLabel: LocalizedStringResource {
        switch self {
        case .loans: .Care.lendItem
        case .services: .Care.sendToService
        case .reminders: .Care.addReminder
        case .maintenance: .Care.addMaintenance
        case .supplies: .Care.addSupply
        }
    }

    var editLabel: LocalizedStringResource {
        switch self {
        case .loans: .Care.editLoan
        case .services: .Care.editService
        case .reminders: .Care.editReminder
        case .maintenance: .Care.editMaintenance
        case .supplies: .Care.editSupply
        }
    }

    var deleteLabel: LocalizedStringResource {
        switch self {
        case .loans: .Care.deleteLoan
        case .services: .Care.deleteService
        case .reminders: .Care.deleteReminder
        case .maintenance: .Care.deleteMaintenance
        case .supplies: .Care.deleteSupply
        }
    }

    /// The title of the sheet that ends a record, and the short word on its button. Nil for a kind that has no end.
    var finishLabels: (title: LocalizedStringResource, button: LocalizedStringResource)? {
        switch self {
        case .loans: (.Care.markReturned, .Care.returnedAction)
        case .services: (.Care.markBack, .Care.backAction)
        case .maintenance: (.Care.markDone, .Care.doneAction)
        case .reminders, .supplies: nil
        }
    }
}

extension CareRecord {
    /// What it is about, in a few words.
    var heading: String {
        switch kind {
        case .loans: String(localized: .Care.lentTo(fields.name))
        case .services: String(localized: .Care.inServiceAt(fields.name))
        case .reminders, .maintenance, .supplies: fields.name
        }
    }

    /// What stands below the heading on the page of the item. Nil when there is nothing to say.
    func detail(on today: Day) -> CareDetail? {
        switch kind {
        case .supplies:
            return URL(string: fields.link)?.host().map { CareDetail(text: $0, isLate: false) }
        case .maintenance:
            let day = fields.isOn ? due?.shown : String(localized: .Care.paused)
            let interval = Int(fields.interval).map { String(localized: .Care.everyDays($0)) }
            return CareDetail([day, interval], isLate: isLate(on: today))
        case .loans, .services, .reminders:
            return CareDetail([due?.shown], isLate: isLate(on: today))
        }
    }
}

/// A line with a date. A late one begins with a word that says so. The line breaks only between its parts.
struct CareDetail: Hashable {
    let text: String
    let isLate: Bool

    init(text: String, isLate: Bool) {
        self.text = (isLate ? String(localized: .Care.trackingOverdueDate(text)) : text)
            .replacing(" ", with: "\u{A0}")
            .replacing("·\u{A0}", with: "· ")
        self.isLate = isLate
    }

    init?(_ parts: [String?], isLate: Bool) {
        let parts = parts.compactMap { $0 }
        guard !parts.isEmpty else { return nil }
        self.init(text: parts.joined(separator: " · "), isLate: isLate)
    }
}

/// Shows that something is late by a symbol and a word, and not only by the color.
struct CareDetailLabel: View {
    @Environment(\.dynamicTypeSize) private var typeSize
    let detail: CareDetail

    var body: some View {
        Group {
            if typeSize.isAccessibilitySize {
                // Beside the symbol, or in one line with the next word, a large word would break in the middle.
                VStack(alignment: .leading, spacing: 2) {
                    if detail.isLate { symbol }
                    Text(verbatim: detail.text.replacing("\u{A0}", with: " "))
                }
            } else {
                HStack(alignment: .firstTextBaseline, spacing: 4) {
                    if detail.isLate { symbol }
                    Text(verbatim: detail.text)
                }
            }
        }
        .foregroundStyle(detail.isLate ? .brandDanger : .brandMuted)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: detail.text))
    }

    private var symbol: Image { Image(systemName: "exclamationmark.circle.fill") }
}
