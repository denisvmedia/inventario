import InventarioCore
import SwiftUI
import UIKit

/// A row of the details of an item.
struct ItemFact: Identifiable, Equatable {
    enum Target: Equatable {
        case web(WebAddress)
        case item(Item.ID)
    }

    let id: String
    let name: String
    let value: String
    /// Where a tap leads.
    var target: Target?

    /// What Copy gives. It is the complete address of a link.
    var copy: String { if case .web(let address) = target { address.url.absoluteString } else { value } }

    /// Everything that is recorded, in the order of the page. What is blank has no row.
    static func all(of item: Item, in workspace: Workspace) -> [ItemFact] {
        var facts: [ItemFact] = []
        func add(_ name: LocalizedStringResource, _ value: String?, id: String? = nil) {
            facts.append(ItemFact(id: id ?? name.key, name: String(localized: name), value: value ?? ""))
        }
        let (currency, prices) = (workspace.inventory.currency, item.summary.prices)
        add(.Items.filterType, workspace.itemTypes.first { $0.slug == item.summary.type }?.label)
        add(.Item.quantityLabel, item.count > 1 ? item.count.formatted() : nil)
        add(.Item.serialNumber, item.serials.joined(separator: "\n"))
        add(.Item.partNumbers, item.partNumbers.joined(separator: "\n"))
        add(.Item.purchasePrice, prices.purchase?.price(in: prices.currency.isBlank ? currency : prices.currency))
        add(.Item.currentValue, prices.current?.price(in: currency))
        add(.Item.purchaseDate, item.purchaseDate?.shown)
        add(.Items.seller, workspace.sellers.first { $0.id == item.seller }?.name)
        add(.Items.webTags, item.tags.map(workspace.label(ofTag:)).joined(separator: ", "))
        facts += workspace.customFields.compactMap { ItemFact($0, of: item) }
        for (number, link) in item.webLinks.enumerated() {
            let address = WebAddress(link)
            facts.append(
                ItemFact(
                    id: "link-\(number)", name: String(localized: .Item.webLink), value: address?.shown ?? link,
                    target: address.map(Target.web)
                )
            )
        }
        return facts.filter { !$0.value.isBlank }
    }

    private init(id: String, name: String, value: String, target: Target? = nil) {
        self.id = id
        self.name = name
        self.value = value
        self.target = target
    }

    /// Nil for a field that the item has no value of.
    private init?(_ field: CustomField, of item: Item) {
        guard let value = item.customValues[field.id], !value.isNull else { return nil }
        self.init(id: "field-\(field.id)", name: field.name, value: value.text)
        switch field.kind {
        case .boolean:
            self = with(String(localized: value.flag == true ? .Item.yes : .Item.no))
        case .date:
            self = with(Day(value.text, in: .current)?.shown ?? value.text)
        case .select:
            self = with(field.options.first { $0.id == value.text }?.label ?? value.text)
        case .money:
            let currency = value["currency"].text
            let amount = Decimal(string: value["amount"].text, locale: Locale(identifier: "en_US_POSIX"))
            self = with(amount?.price(in: currency) ?? value.text)
        case .itemLink:
            // An item in Trash has no page.
            let linked = item.linkedItems[value.text]
            let name = linked?.name ?? ""
            self = with(
                name.isBlank ? String(localized: .Item.linkedItem) : name,
                target: linked?.isInTrash == true ? nil : .item(value.text)
            )
        case .url, .text, .longText, .number, nil:
            if let address = WebAddress(value.text) { self = with(address.shown, target: .web(address)) }
        }
    }

    private func with(_ value: String, target: Target? = nil) -> ItemFact {
        ItemFact(id: id, name: name, value: value, target: target)
    }
}

/// A name and its value: in one line when both fit, else one below the other.
struct ItemFactRow: View {
    @Environment(\.open) private var open
    @Environment(\.openWeb) private var openWeb
    let fact: ItemFact

    var body: some View {
        Group {
            if let target = fact.target {
                Button {
                    switch target {
                    case .web(let address): openWeb(address)
                    case .item(let id): open(.item(id: id))
                    }
                } label: {
                    content.foregroundStyle(.tint)
                }
                .buttonStyle(PageRowStyle())
            } else {
                content
            }
        }
        .copies(fact.copy)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("fact-\(fact.id)")
    }

    private var content: some View {
        ViewThatFits(in: .horizontal) {
            HStack(alignment: .firstTextBaseline, spacing: 16) {
                Text(verbatim: fact.name).foregroundStyle(.brandMuted)
                Spacer(minLength: 0)
                Text(verbatim: fact.value).multilineTextAlignment(.trailing)
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: fact.name).font(.subheadline).foregroundStyle(.brandMuted)
                Text(verbatim: fact.value)
            }
        }
        .pageRow()
    }
}

/// Copies a text after a long press on it, and says so.
private struct Copies: ViewModifier {
    @Environment(Banners.self) private var banners: Banners?
    let text: String

    func body(content: Content) -> some View {
        content
            .contextMenu { Button(.Item.copy, systemImage: "doc.on.doc", action: copy) }
            .accessibilityAction(named: Text(.Item.copy), copy)
    }

    private func copy() {
        UIPasteboard.general.string = text
        banners?.show(.Item.copied)
    }
}

extension View {
    /// Offers to copy `text` after a long press.
    func copies(_ text: String) -> some View { modifier(Copies(text: text)) }
}

/// Opens an address in the browser, or says that nothing could.
struct OpenWebAction {
    var openURL: OpenURLAction?
    var banners: Banners?

    func callAsFunction(_ address: WebAddress?) {
        guard let address, let openURL else {
            banners?.show(.Item.errorOpenLink)
            return
        }
        openURL(address.url) { [banners] isOpen in if !isOpen { banners?.show(.Item.errorOpenLink) } }
    }
}

extension EnvironmentValues {
    @Entry var openWeb = OpenWebAction()
}
