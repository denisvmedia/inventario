struct ItemsScreen: View {
    func load() async throws {
        items = try await client.send(Items.list)
        item = try await client.send(Items.open)
    }

    func save(isNew: Bool) async throws {
        try await client.send(isNew ? Items.create : Items.change)
        try await client.send(Items.delete)
    }
}
