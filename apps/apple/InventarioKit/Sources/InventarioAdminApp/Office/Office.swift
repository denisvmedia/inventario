import Foundation
import InventarioCore
import Observation

enum OfficeRoute: Hashable, Codable {
    case settings, tenant(String), users(String), groups(String), recognition(String), group(String), user(String)
}

enum OfficeTab: Int, CaseIterable {
    case tenants, groups, jobs

    var title: LocalizedStringResource {
        switch self {
        case .tenants: .Office.tenants
        case .groups: .Office.inventories
        case .jobs: .Office.failedJobsShort
        }
    }
}

/// Each sign-in gets its own navigation and list revisions. A change refreshes the previous pages in place.
@Observable
final class Office {
    let connection: Connection
    let model: OperatorModel
    let connections: Connections
    var borrowed: Borrowed?
    var opening = false
    var expiryNotice: LocalizedStringResource?
    var path: [OfficeRoute] = []
    var tab = OfficeTab.tenants
    var revision = 0
    var notice: LocalizedStringResource?

    init(_ connection: Connection, model: OperatorModel, connections: Connections) {
        self.connection = connection
        self.model = model
        self.connections = connections
    }

    var full: Bool {
        guard case .loaded(let profile) = model.stage else { return false }
        return profile.role == .platformAdmin
    }

    func changed(_ message: LocalizedStringResource? = nil) {
        revision += 1
        notice = message
    }
}

/// Admin lists use both flat records and JSON:API resources.
struct OfficeRow: Identifiable, Equatable, Confidential {
    let id: String
    let fields: JSONValue

    init(_ row: JSONValue) throws {
        fields = row["attributes"].isNull ? row : row["attributes"]
        id = row["id"].text.isEmpty ? fields["id"].text : row["id"].text
        guard !id.isEmpty else { throw Failure.unexpected }
    }

    subscript(_ name: String) -> JSONValue { fields[name] }
    var name: String { self["name"].text }
    var email: String { self["email"].text }
    var person: String { name.isEmpty ? email : name }
    var active: Bool { self["status"].text == "active" }
    var tenantID: String { self["tenant_id"].text }
    var waiting: Bool { self["awaits_email_confirmation"].flag == true }
    var blocked: Bool { self["is_active"].flag == false && !waiting }
    var systemAdmin: Bool { self["is_system_admin"].flag == true }
    var lastLogin: Date? { self["last_login_at"].moment }
    var tenantState: LocalizedStringResource? {
        switch self["status"].text {
        case "suspended": .Office.tenantSuspended
        case "inactive": .Office.tenantInactive
        default: nil
        }
    }
}

/// Only nonempty query parameters go on the wire. In particular an empty tenant means all tenants.
extension Dictionary where Key == String, Value == String {
    var parameters: [URLQueryItem] {
        keys.sorted().compactMap { key in
            guard let value = self[key], !value.isEmpty else { return nil }
            return URLQueryItem(name: key, value: value)
        }
    }
}

enum OfficeList: Equatable {
    case tenants
    case groups(String)
    case users(String)
    case jobs(String)

    var prompt: LocalizedStringResource? {
        switch self {
        case .tenants: .Office.searchTenants
        case .users: .Office.searchUsers
        case .groups: .Office.searchInventories
        case .jobs: nil
        }
    }

    var empty: LocalizedStringResource {
        switch self {
        case .tenants: .Office.tenantsEmpty
        case .users: .Office.usersEmpty
        case .groups: .Office.inventoriesEmpty
        case .jobs: .Office.failedJobsEmpty
        }
    }

    func load(_ connection: Connection, page: Int, search: String, filter: String) async throws -> Page<OfficeRow> {
        var query = ["page": String(page), "per_page": String(PageSize.scrolled)]
        let result: JSONValue
        query["sort"] = "name"
        query["q"] = search.trimmingCharacters(in: .whitespacesAndNewlines)
        switch self {
        case .tenants:
            result = try await connection.api(OfficeCalls.tenants, query: query.parameters)
        case .groups(let tenant):
            query["tenantID"] = tenant
            query["status"] = filter
            result = try await connection.api(OfficeCalls.groups, query: query.parameters)
        case .users(let tenant):
            query["is_active"] = filter
            result = try await connection.api(OfficeCalls.users, tenant, query: query.parameters)
        case .jobs(let tenant):
            query["sort"] = nil
            query["q"] = nil
            query["type"] = filter
            query["tenantID"] = tenant
            result = try await connection.api(OfficeCalls.jobs, query: query.parameters)
        }
        let entries = try result.rows().map(OfficeRow.init)
        let total = result["meta"]["total"].int ?? entries.count
        return Page(entries: entries, hasMore: page * PageSize.scrolled < total, total: total)
    }
}
