import InventarioCore
import SwiftUI

extension Role {
    var title: LocalizedStringResource {
        switch self {
        case .viewer: .Inventory.roleViewer
        case .user: .Inventory.roleUser
        case .admin: .Inventory.roleAdmin
        case .owner: .Inventory.roleOwner
        }
    }

    /// What somebody with this role may do.
    var hint: LocalizedStringResource {
        switch self {
        case .viewer: .Inventory.roleViewerHint
        case .user: .Inventory.roleUserHint
        case .admin: .Inventory.roleAdminHint
        case .owner: .Inventory.roleOwnerHint
        }
    }
}

/// A choice between roles, each with what it allows.
struct RolePicker: View {
    let roles: [Role]
    @Binding var role: Role?

    var body: some View {
        Section {
            ForEach(roles, id: \.self) { role in
                let isChosen = role == self.role
                Button { self.role = role } label: {
                    HStack(spacing: 12) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(role.title).foregroundStyle(Color.primary)
                            Text(role.hint).font(.note).foregroundStyle(.brandMuted)
                        }
                        .multilineTextAlignment(.leading)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        if isChosen { Image(systemName: "checkmark").fontWeight(.semibold).foregroundStyle(.tint) }
                    }
                    .contentShape(.rect)
                }
                .accessibilityElement(children: .combine)
                .accessibilityAddTraits(isChosen ? .isSelected : [])
                .accessibilityIdentifier("role-\(role.rawValue)")
            }
        } header: {
            SectionName(.Inventory.role)
        }
        .listRowBackground(Color.brandSurface)
    }
}
