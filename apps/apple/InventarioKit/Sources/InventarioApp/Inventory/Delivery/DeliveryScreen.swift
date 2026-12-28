import InventarioCore
import SwiftUI

struct DeliveryScreen: View {
    @State private var creating = false
    @State private var tokens: PageLoader<[AccessToken]>
    private let workspace: Workspace
    private let setup: Paperless

    init(_ workspace: Workspace) {
        self.workspace = workspace
        setup = Paperless(workspace.connection.endpoint, inventory: workspace.inventory)
        _tokens = State(initialValue: PageLoader {
            try await workspace.connection.accessTokens().filter {
                $0.scope == .intake && $0.inventory == workspace.inventory.id
            }
        })
    }

    var body: some View {
        if workspace.inventory.canWrite {
            List {
                Group {
                    Section {
                        Text(.Delivery.deliveryIntro)
                        Button(.Delivery.deliveryToken) { creating = true }
                            .accessibilityIdentifier("delivery-token")
                        copy(Text(.Delivery.deliveryAddress), setup.address, "address")
                    }
                    Section {
                        if let failure = tokens.failure {
                            FailureRow(failure) { Task { await tokens.load() } }
                        } else if let rows = tokens.value {
                            ForEach(rows) { token in
                                VStack(alignment: .leading) {
                                    Text(verbatim: token.name)
                                    Text(token.lastUse.map { .Account.tokenUsed($0.moment) } ?? .Account.tokenUnused)
                                        .font(.note)
                                        .foregroundStyle(.brandMuted)
                                }
                            }
                        } else { ProgressLine() }
                    }
                    Section {
                        Text(.Delivery.deliveryPaperless)
                        if let guide = Paperless.guide { Link(.Delivery.deliveryGuide, destination: guide) }
                        ForEach(Paperless.fields) { field in
                            copy(Text(verbatim: field.id), field.value, field.id)
                        }
                    } header: {
                        Text(verbatim: "Paperless-ngx")
                    }
                }
                .listRowBackground(Color.brandSurface)
            }
            .pageList(.Inventory.delivery)
            .toolbar {
                ShareLink(item: setup.instructions) {
                    Label(.Account.share, systemImage: "square.and.arrow.up")
                }
                .accessibilityIdentifier("share-delivery")
            }
            .task(id: workspace.version) { await tokens.load() }
            .refreshable { await tokens.load() }
            .sheet(isPresented: $creating) {
                TokenSheet(workspace.connection, inventories: [workspace.inventory], delivery: workspace.inventory) {
                    Task { await tokens.load() }
                }
            }
        }
    }

    private func copy(_ name: Text, _ value: String, _ id: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            name.font(.fieldName)
            Text(verbatim: value).font(.body.monospaced()).accessibilityIdentifier("delivery-\(id)")
            CopyButton(value).buttonStyle(.borderless).accessibilityHint(name)
        }
    }
}
