import InventarioCore
import SwiftUI

struct ItemTypesScreen: View {
    let workspace: Workspace

    init(_ workspace: Workspace) { self.workspace = workspace }

    var body: some View {
        OrganizeList(
            workspace: workspace, title: .Settings.webItemTypes, symbol: "square.grid.2x2",
            empty: .Organize.typesEmpty, hint: .Organize.typesEmptyHint, add: .Organize.addType
        ) { connection, inventory in
            try await connection.itemTypes(of: inventory)
        } entry: { type, all in
            var query = CatalogQuery()
            query.type = type.slug
            return .init(
                name: type.label, detail: itemCount(type.itemCount), symbol: type.symbol,
                query: type.itemCount > 0 ? query.text : nil, deletion: type.deletion(in: all)
            )
        } editor: { type, all in
            // An empty stored icon uses the symbol of the type. Only new types start with Package.
            TypeEditor(workspace: workspace, type: type, all: all, icon: type?.icon ?? "package")
        }
    }
}

private extension ItemType {
    func deletion(in types: [ItemType]) -> Deletion? {
        let targets = types.filter { $0.id != id }
        guard !targets.isEmpty else { return nil }
        return Deletion(
            message: isUsed ? .Organize.moveTypeItems(label) : .Organize.deleteNamedConfirmation(label),
            change: .delete(self), reassign: isUsed ? self : nil, targets: targets
        )
    }
}

struct TypeEditor: View {
    let workspace: Workspace
    let type: ItemType?
    let all: [ItemType]
    @State var icon: String

    static func symbols(including original: String?) -> [(key: String, value: String)] {
        let known = Array(ItemType.symbols)
        guard let original, !original.isEmpty, !known.contains(where: { $0.key == original }) else { return known }
        return [(original, ItemType.symbol(of: ""))] + known
    }

    var body: some View {
        EntryForm(
            workspace, title: type == nil ? .Organize.addType : .Organize.editType, label: .Organize.typeName,
            name: type?.label, limit: 50, deletion: type?.deletion(in: all)
        ) { name in
            .type(type, shownAs: type?.label ?? "", name: name, icon: icon)
        } fields: { _ in
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 46))], spacing: 8) {
                ForEach(Self.symbols(including: type?.icon), id: \.key) { choice in
                    Button { icon = choice.key } label: {
                        Image(systemName: choice.value)
                            .font(.system(size: 22))
                            .foregroundStyle(icon == choice.key ? Color.brandOnAccent : Color.primary)
                            .frame(maxWidth: .infinity, minHeight: 46)
                            .background(icon == choice.key ? Color.accentColor : Color.brandBackground,
                                        in: .rect(cornerRadius: 12))
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(Text(verbatim: choice.key.replacing("-", with: " ")))
                    .accessibilityAddTraits(icon == choice.key ? .isSelected : [])
                    .accessibilityIdentifier("symbol-\(choice.key)")
                }
            }
            .padding(.vertical, 6)
        }
    }
}
