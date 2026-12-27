import InventarioCore
import SwiftUI

/// The products on a receipt or on a photo of several things.
struct ProductSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var typeSize
    let model: FormModel

    var body: some View {
        let products = model.products
        NavigationStack {
            List {
                ForEach(products.indices, id: \.self) { index in
                    row(products[index], isChosen: index == model.form?.recognized?.chosen) {
                        model.choose(product: index)
                        dismiss()
                    }
                }
            }
            .contentMargins(.top, 4, for: .scrollContent)
            .scrollContentBackground(.hidden)
            .background(Color.brandBackground, ignoresSafeAreaEdges: .all)
            .safeAreaBar(edge: .bottom) {
                if model.canReviewAll {
                    MainButton(.Camera.addAllProducts(products.count), isBusy: false, action: model.reviewAll)
                        .padding(.horizontal, 20)
                        .padding(.vertical, 8)
                }
            }
            .navigationTitle(Text(.Camera.chooseProduct))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(role: .close) { dismiss() }.accessibilityIdentifier("close-choice")
                }
            }
        }
        .presentationDetents(typeSize.isAccessibilitySize || products.count > 5 ? [.large] : [.medium, .large])
    }

    private func row(_ product: ScannedProduct, isChosen: Bool, choose: @escaping () -> Void) -> some View {
        Button(action: choose) {
            HStack(spacing: 12) {
                Image(systemName: ItemType.symbol(of: product.type, in: model.context.types))
                    .foregroundStyle(.tint)
                    .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
                    .frame(width: 28)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text(verbatim: product.name.isBlank ? String(localized: .Camera.untitledDraft) : product.name)
                    let detail = [product.brand, price(of: product)].filter { !$0.isBlank }.joined(separator: " · ")
                    if !detail.isEmpty { Text(verbatim: detail).font(.note).foregroundStyle(.brandMuted) }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                if isChosen { Image(systemName: "checkmark").fontWeight(.semibold).foregroundStyle(.tint) }
            }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .listRowBackground(Color.brandSurface)
        .accessibilityAddTraits(isChosen ? .isSelected : [])
        .accessibilityIdentifier("product")
    }

    private func price(of product: ScannedProduct) -> String {
        guard let price = product.price else { return "" }
        return price.amount.money(in: price.currency.isEmpty ? model.context.currency : price.currency)
    }
}
