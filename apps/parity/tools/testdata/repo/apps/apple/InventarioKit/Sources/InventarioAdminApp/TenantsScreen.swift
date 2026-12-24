enum AdminRoute: String {
    case tenants = "tenants"
}

struct TenantsScreen: View {
    func load() async throws { tenants = try await client.send(Operations.Tenants.list) }
}
