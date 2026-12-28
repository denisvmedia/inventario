import Foundation

extension Connection {
    public func backups(in inventory: Inventory) async throws -> [Backup] {
        try await api(BackupCalls.list, inventory.slug).rows().map(Backup.init)
    }

    public func backup(_ id: String, in inventory: Inventory) async throws -> BackupDetails {
        let start = try current()
        let record = try await api(BackupCalls.one, inventory.slug, id)
        try latest(of: start)
        let history = try await api(BackupCalls.history, inventory.slug, id)
        return try BackupDetails(backup: Backup(record["data"]), history: history.rows().map(BackupRestore.init))
    }

    /// An empty selection means the whole inventory.
    public func makeBackup(
        in inventory: Inventory, description: String, locations: [Location] = [], includeFiles: Bool = true
    ) async throws {
        guard inventory.canManagePlaces else { throw Failure.forbidden }
        guard !description.isBlank, description.unicodeScalars.count <= 500 else { throw Failure.invalidFields }
        var attributes: JSONObject = [
            "type": locations.isEmpty ? "full_database" : "selected_items",
            "description": .text(description), "include_file_data": .flag(includeFiles)
        ]
        if !locations.isEmpty {
            attributes["selected_items"] = .list(locations.map { location in
                ["id": .text(location.id), "type": "location", "include_all": true, "name": .text(location.name)]
            })
        }
        _ = try await api(
            BackupCalls.create, inventory.slug, body: ["data": ["type": "exports", "attributes": .object(attributes)]]
        )
    }

    public func deleteBackup(_ id: String, in inventory: Inventory) async throws {
        guard inventory.canManagePlaces else { throw Failure.forbidden }
        _ = try await api(BackupCalls.delete, inventory.slug, id)
    }

    public func restore(
        _ backup: Backup, in inventory: Inventory, way: RestoreWay = .add, trial: Bool = true
    ) async throws {
        guard inventory.canManagePlaces else { throw Failure.forbidden }
        let attributes: JSONValue = [
            "description": .text(backup.description.isBlank ? "Restore" : backup.description),
            "options": ["strategy": .text(way.rawValue), "dry_run": .flag(trial)]
        ]
        _ = try await api(
            BackupCalls.restore, inventory.slug, backup.id,
            body: ["data": ["type": "restores", "attributes": attributes]]
        )
    }

    /// A signed URL refers to an ordinary file. A short response without a Content-Length must also fail.
    public func download(_ backup: Backup, in inventory: Inventory, to file: URL) async throws {
        let source = LinkSource(operation: BackupCalls.link, parameters: [inventory.slug, backup.id]) {
            let link = $0["attributes"]["url"].text
            return link.isBlank ? nil : link
        }
        let start = try current()
        _ = try await fetch(Files.original, at: nil, or: source, to: Target(file: file), since: start)
        do {
            try latest(of: start)
            try Task.checkCancellation()
            let size = try file.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0
            guard size > 0, backup.bytes == 0 || size == backup.bytes else { throw Failure.network }
        } catch {
            try? FileManager.default.removeItem(at: file)
            throw error
        }
    }

    /// The upload returns a temporary path, not a file ID. Save that path before asking for the import so a retry
    /// after a refusal never sends the same archive again.
    func importBackup(_ upload: UploadTry, as start: SignedIn) async throws {
        let record = upload.record
        let group = [record.target.inventory]
        let path: String
        if let sent = record.sent {
            path = sent
        } else {
            let form = try await MultipartForm.write([
                UploadFile(upload.asset, name: record.title, mimeType: "application/octet-stream")
            ])
            defer { form.remove() }
            let answer = try await step(BackupCalls.upload, group, as: start, body: .form(form))
            let row = answer["attributes"].isNull ? answer["data"] : answer
            guard let name = row["attributes"]["fileNames"].texts.first, !name.isBlank else {
                throw Failure.unexpected
            }
            path = name
            var saved = record
            saved.sent = path
            try await upload.save(saved)
        }
        let attributes: JSONValue = [
            "description": .text(record.title), "source_file_name": .text(record.title), "source_file_path": .text(path)
        ]
        _ = try await step(
            BackupCalls.register, group, as: start, body: .json(["data": ["type": "exports", "attributes": attributes]])
        )
    }
}
