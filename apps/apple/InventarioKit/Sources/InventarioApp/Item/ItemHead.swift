import InventarioCore
import SwiftUI

/// What an item is and where it is: its name, its maker, its place, its number and its status.
struct ItemHead: View {
    @Environment(\.open) private var open
    let summary: ListedItem
    /// Nil until the server has answered.
    let item: Item?
    let workspace: Workspace

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                Text(verbatim: summary.name)
                    .font(.title.bold())
                    .accessibilityAddTraits(.isHeader)
                    .accessibilityIdentifier("item-name")
                if !maker.isEmpty {
                    Text(verbatim: maker).foregroundStyle(.brandMuted).accessibilityIdentifier("item-maker")
                }
            }
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 8) { chips }
                VStack(alignment: .leading, spacing: 8) { chips }
            }
            if let status = summary.status, status != .inUse {
                VStack(alignment: .leading, spacing: 4) {
                    Text(verbatim: line(of: status))
                        .font(.headline)
                        .foregroundStyle(.tint)
                        .accessibilityIdentifier("item-status")
                    if let note = item?.statusNote, !note.isBlank {
                        Text(verbatim: note).foregroundStyle(.brandMuted).copies(note)
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var maker: String {
        [item?.brand, item?.model].compactMap { $0 }.filter { !$0.isBlank }.joined(separator: " ")
    }

    @ViewBuilder private var chips: some View {
        if let area = summary.area {
            // The places of the inventory can be on their way, and somebody can have deleted this one.
            if let name = workspace.name(ofArea: area) {
                Button {
                    open(.place(.area, id: area))
                } label: {
                    Chip(text: name, symbol: "mappin.and.ellipse", isLink: true)
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("item-area")
            }
        } else {
            Chip(text: String(localized: .Items.unassigned), symbol: "mappin.slash")
                .accessibilityIdentifier("item-area")
        }
        if !summary.assetID.isEmpty {
            Chip(text: summary.assetID, symbol: "number")
                .copies(summary.assetID)
                .accessibilityIdentifier("item-asset-id")
        }
    }

    private func line(of status: ItemStatus) -> String {
        let currency = summary.prices.currency.isBlank ? workspace.inventory.currency : summary.prices.currency
        let texts = [
            String(localized: status.label), item?.statusDate?.shown, item?.salePrice?.price(in: currency)
        ]
        return texts.compactMap { $0 }.joined(separator: " · ")
    }

    private struct Chip: View {
        let text: String
        let symbol: String
        var isLink = false

        var body: some View {
            HStack(spacing: 6) {
                Image(systemName: symbol).foregroundStyle(.tint).accessibilityHidden(true)
                Text(verbatim: text)
                if isLink {
                    Image(systemName: "chevron.forward").font(.caption.weight(.semibold))
                        .foregroundStyle(.brandMuted).accessibilityHidden(true)
                }
            }
            .font(.subheadline)
            .padding(.horizontal, 14)
            .padding(.vertical, 8)
            .frame(minHeight: 36)
            .background(Color.brandSurface, in: .rect(cornerRadius: 18))
            // The target of a tap is higher than the chip.
            .padding(.vertical, 4)
            .contentShape(.rect)
            .padding(.vertical, -4)
            .accessibilityElement(children: .combine)
        }
    }
}

/// The warranty of an item that is in use.
struct WarrantySection: View {
    let summary: ListedItem
    let notes: String

    var body: some View {
        if let state = summary.warranty(on: .today()), let expiry = summary.warrantyExpiry {
            PageSection {
                HStack(alignment: .firstTextBaseline, spacing: 14) {
                    Image(systemName: state == .expired ? "xmark.shield" : "checkmark.shield")
                        .foregroundStyle(state == .active ? AnyShapeStyle(.tint) : AnyShapeStyle(.brandDanger))
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(state.label)
                        Text(.Item.warrantyUntil(expiry.shown))
                            .font(.subheadline)
                            .foregroundStyle(state == .active ? .brandMuted : .brandDanger)
                        if !notes.isBlank { Text(verbatim: notes).font(.subheadline).foregroundStyle(.brandMuted) }
                    }
                }
                .pageRow()
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier("warranty")
            }
        }
    }
}
