import Foundation

/// A saved row has an ID and a hint. Only an edit can have a key, which is never read back.
public struct PhotoProvider: Identifiable, Equatable, Sendable, Confidential {
    public let id: String
    public let hint: String
    public var kind: String
    public var model: String
    public var address: String
    public var effort: RecognitionEffort
    public var key = ""

    public init() {
        id = ""
        hint = ""
        kind = "anthropic"
        model = ""
        address = ""
        effort = .usual
    }

    init(_ row: JSONValue) throws {
        id = try row.needed("id")
        hint = row["api_key_hint"].text
        kind = try row.needed("kind")
        model = try row.needed("model")
        address = row["base_url"].text
        effort = RecognitionEffort(rawValue: row["effort"].text) ?? .usual
    }

    public var valid: Bool {
        !model.isBlank && model.unicodeScalars.count <= 100 && address.unicodeScalars.count <= 2048
            && (!id.isEmpty || !key.isBlank)
    }

    var input: JSONValue {
        [
            "id": .text(id), "kind": .text(kind), "model": .text(model.trimmed),
            "base_url": .text(address.trimmed), "effort": .text(effort.rawValue), "api_key": .text(key.trimmed)
        ]
    }
}

/// Keep the revision with the rows it belongs to. After a conflict the user must make the edit again.
public struct ProviderSettings: Sendable {
    public static let limit = 5
    public let source: String
    public let allowed: Bool
    public var groupsAllowed: Bool?
    public var mode: RecognitionMode
    public var providers: [PhotoProvider]
    let revision: Int

    init(_ data: JSONValue, tenant: Bool = false) throws {
        guard let revision = data["revision"].int, let mode = RecognitionMode(rawValue: data["mode"].text),
              let allowed = data[tenant ? "tenant_providers_allowed" : "allowed"].flag else {
            throw Failure.unexpected
        }
        groupsAllowed = tenant ? data["groups_allowed"].flag : nil
        if tenant && groupsAllowed == nil { throw Failure.unexpected }
        self.revision = revision
        self.mode = mode
        self.allowed = allowed
        source = data["source"].text
        providers = try data["providers"].list.map(PhotoProvider.init)
        guard Set(providers.map(\.id)).count == providers.count else { throw Failure.unexpected }
    }

    public func promoting(_ provider: PhotoProvider) -> Self {
        var next = self
        if let index = providers.firstIndex(of: provider), index > 0 {
            next.providers.swapAt(index, index - 1)
        }
        return next
    }

    public func removing(_ provider: PhotoProvider) -> Self {
        var next = self
        next.providers.removeAll { $0.id == provider.id }
        if next.providers.isEmpty { next.mode = .inherit }
        return next
    }

    func editing(_ provider: PhotoProvider) throws -> Self {
        guard allowed, provider.valid else { throw Failure.invalidFields }
        var next = self
        if provider.id.isEmpty {
            guard providers.count < Self.limit else { throw Failure.invalidFields }
            next.providers.append(provider)
        } else {
            guard let index = providers.firstIndex(where: { $0.id == provider.id }) else { throw Failure.conflict }
            next.providers[index] = provider
        }
        next.mode = .custom
        return next
    }

    var input: JSONValue {
        var fields: JSONObject = [
            "revision": .number(JSONNumber(revision)), "mode": .text(mode.rawValue),
            "providers": .list(providers.map(\.input))
        ]
        fields["groups_allowed"] = groupsAllowed.map(JSONValue.flag)
        return .object(fields)
    }
}

public enum ProviderCheck: Sendable {
    case saved(ProviderSettings)
    case refusedKey, unavailable
}

public struct ProviderService: Sendable {
    private let connection: Connection
    private let target: String
    private let tenant: Bool
    public let editable: Bool

    public init(_ connection: Connection, inventory: Inventory) {
        self.connection = connection
        target = inventory.id
        tenant = false
        editable = true
    }

    package init(_ connection: Connection, tenant: String, editable: Bool) {
        self.connection = connection
        target = tenant
        self.tenant = true
        self.editable = editable
    }

    public func settings() async throws -> ProviderSettings {
        let read = tenant ? OfficeCalls.readProviders : ProviderCalls.read
        return try ProviderSettings(await connection.api(read, target)["data"], tenant: tenant)
    }

    /// Reordering and mode changes cannot supply credentials or introduce providers.
    public func save(_ settings: ProviderSettings) async throws -> ProviderSettings {
        guard editable else { throw Failure.forbidden }
        guard settings.allowed, settings.providers.allSatisfy({ !$0.id.isEmpty && $0.key.isEmpty }) else {
            throw Failure.invalidFields
        }
        return try await replace(settings)
    }

    public func check(_ provider: PhotoProvider, in settings: ProviderSettings) async throws -> ProviderCheck {
        guard editable else { throw Failure.forbidden }
        let next = try settings.editing(provider)
        let test = tenant ? OfficeCalls.testProvider : ProviderCalls.test
        let signIn = try await connection.current()
        let result = try await connection.api(test, target, body: ["provider": provider.input])["data"]
        guard result["ok"].flag == true else {
            return result["error"].text == "auth" ? .refusedKey : .unavailable
        }
        _ = try await connection.latest(of: signIn)
        return .saved(try await replace(next))
    }

    private func replace(_ settings: ProviderSettings) async throws -> ProviderSettings {
        let replace = tenant ? OfficeCalls.replaceProviders : ProviderCalls.replace
        let result = try await connection.api(replace, target, body: settings.input)
        return try ProviderSettings(result["data"], tenant: tenant)
    }

    /// Nil when the switch does not apply to this inventory.
    public func documents() async throws -> Bool? {
        guard !tenant else { return nil }
        let result = try await connection.api(ProviderCalls.documents, target)["data"]
        return result["available"].flag == true ? result["enabled"].flag : nil
    }

    public func scan(_ enabled: Bool) async throws {
        guard !tenant else { throw Failure.forbidden }
        _ = try await connection.api(ProviderCalls.scan, target, body: ["enabled": .flag(enabled)])
    }
}
