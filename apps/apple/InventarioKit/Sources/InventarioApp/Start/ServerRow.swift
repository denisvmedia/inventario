import InventarioCore
import SwiftUI

/// The server in use, with the way to another one, as a row of a form or a list.
public struct ServerRow: View {
    @Environment(\.changeServer) private var changeServer
    @Environment(\.dynamicTypeSize) private var typeSize
    private let endpoint: Endpoint

    public init(_ endpoint: Endpoint) {
        self.endpoint = endpoint
    }

    public var body: some View {
        let layout = typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8)) : AnyLayout(HStackLayout(spacing: 12))
        layout {
            VStack(alignment: .leading, spacing: 4) {
                Text(.Start.serverAddress)
                    .font(.fieldName)
                    .foregroundStyle(.brandMuted)
                Text(verbatim: endpoint.label)
                    .accessibilityIdentifier("server")
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityElement(children: .combine)
            Button { changeServer() } label: { Text(.Start.changeServer).multilineTextAlignment(.leading) }
                .buttonStyle(.borderless)
                .accessibilityIdentifier("change-server")
        }
        .padding(.vertical, 4)
        .listRowBackground(Color.brandSurface)
    }
}
