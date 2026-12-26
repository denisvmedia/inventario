import Foundation
import Synchronization

/// The settings, the members and the invitations of the inventories on a `StubInventario`. All of them are the same.
final class StubHousehold: Sendable {
    private struct Invitation {
        let id: Int
        /// Blank for a link.
        let email: String
        let role: String
    }

    private struct State {
        /// The roles by the ids of the members, in the order of the list.
        var roles = [("user", "owner"), ("partner", "user"), ("child", "viewer")]
        var invitations: [Invitation] = []
        var count = 0
        var hidden: [String] = []
        /// The settings that the person has changed, as JSON.
        var emails: [String: String] = [:]
        var hasCollectionSet = false
        var failedJobs = ["1", "2"]
    }

    static let partner = "partner@example.org"
    private static let people = [
        "user": ("Made-up Person", StubInventario.email), "partner": ("Another Person", partner),
        "child": ("", "child@example.org")
    ]
    private static let fields = [
        "notifications.channel.email": "notificationsChannelEmail",
        "notifications.warranty_expiry": "notificationsWarrantyExpiry",
        "notifications.warranty_lead_times": "notificationsWarrantyLeadTimes",
        "notifications.maintenance_reminder": "notificationsMaintenanceReminder",
        "notifications.maintenance_lead_times": "notificationsMaintenanceLeadTimes",
        "notifications.loan_reminder": "notificationsLoanReminder",
        "notifications.loan_lead_time": "notificationsLoanLeadTime",
        "notifications.item_reminder": "notificationsItemReminder",
        "notifications.weekly_digest": "notificationsWeeklyDigest"
    ]

    private let state = Mutex(State())

    var hiddenSections: [String] { state.withLock { $0.hidden } }

    /// Nil for a request about something else. The path begins after `/api/v1/groups/<id>` or `/api/v1/g/<slug>`.
    func answer(_ method: String, _ path: [String], _ body: [String: Any]) -> Reply? {
        let attributes = (body["data"] as? [String: Any])?["attributes"] as? [String: Any] ?? [:]
        return state.withLock { state in
            switch path.first {
            case "members": Self.members(method, path.dropFirst().first, attributes, &state)
            case "invites": Self.invitations(method, path.dropFirst().first, attributes, &state)
            case "collection-set": Self.collectionSet(method, &state)
            case "settings": Self.emails(path.dropFirst().first, body, &state)
            case "failed-jobs": Self.jobs(method, path, &state)
            case "storage-usage": .json(Self.storage)
            case "hidden-sections": Self.hide(attributes, &state)
            default: nil
            }
        }
    }

    /// The answer has the whole inventory, which this does not know.
    private static func hide(_ attributes: [String: Any], _ state: inout State) -> Reply? {
        state.hidden = attributes["hidden_sections"] as? [String] ?? []
        return nil
    }

    private static func members(
        _ method: String, _ id: String?, _ attributes: [String: Any], _ state: inout State
    ) -> Reply {
        if method == "DELETE" { state.roles.removeAll { $0.0 == id } }
        if method == "PATCH", let index = state.roles.firstIndex(where: { $0.0 == id }) {
            state.roles[index].1 = attributes["role"] as? String ?? ""
        }
        let rows = state.roles.map { id, role in
            let (name, email) = people[id] ?? ("", "")
            return """
                {"id": "m-\(id)", "attributes": {"member_user_id": "\(id)", "role": "\(role)",
                 "user": {"id": "\(id)", "name": "\(name)", "email": "\(email)"}}}
                """
        }
        return .json(#"{"data": [\#(rows.joined(separator: ","))]}"#)
    }

    private static func invitations(
        _ method: String, _ id: String?, _ attributes: [String: Any], _ state: inout State
    ) -> Reply {
        func row(_ invitation: Invitation) -> String {
            """
            {"id": "\(invitation.id)", "attributes": {"token": "made-up-invitation-000\(invitation.id)",
             "role": "\(invitation.role)", "invitee_email": "\(invitation.email)",
             "expires_at": "2036-12-27T18:30:00Z"}}
            """
        }
        switch method {
        case "GET": return .json(#"{"data": [\#(state.invitations.map(row).joined(separator: ","))]}"#)
        case "DELETE":
            state.invitations.removeAll { "\($0.id)" == id }
            return .status(204)
        default:
            // An invitation that is sent again stays as it is.
            if id == nil {
                state.count += 1
                state.invitations.append(Invitation(
                    id: state.count, email: attributes["email"] as? String ?? "",
                    role: attributes["role"] as? String ?? ""
                ))
            }
            return .status(201, #"{"data": \#(state.invitations.last.map(row) ?? "null")}"#)
        }
    }

    private static func collectionSet(_ method: String, _ state: inout State) -> Reply {
        if method != "GET" { state.hasCollectionSet = method == "POST" }
        let has = state.hasCollectionSet
        func rows(_ names: [String], _ id: String) -> String {
            names.map {
                """
                {"key": "\($0)", "name": "\($0)", "state": "\(has ? "added" : "missing")", "\(id)": "\($0)",
                 "removable": \(has)}
                """
            }.joined(separator: ",")
        }
        return .json(
            """
            {"data": {"attributes": {"complete": \(has),
              "item_types": [\(rows(["Art", "Books", "Coins", "Stamps"], "item_type_id"))],
              "custom_fields": [\(rows(["Condition", "Signed"], "custom_field_id"))]}}}
            """
        )
    }

    private static func emails(_ field: String?, _ body: [String: Any], _ state: inout State) -> Reply {
        if let field, let name = fields[field] {
            switch body["value"] {
            case let days as [Int]: state.emails[name] = "\(days)"
            case let value as NSNumber where name.hasSuffix("LeadTime"): state.emails[name] = "\(value.intValue)"
            case let value as NSNumber: state.emails[name] = "\(value.boolValue)"
            default: state.emails[name] = nil
            }
        }
        let settings = state.emails.map { "\"\($0.key)\": \($0.value)" }
        return .json("{\(settings.joined(separator: ","))}")
    }

    private static func jobs(_ method: String, _ path: [String], _ state: inout State) -> Reply {
        if method == "POST" {
            state.failedJobs.removeAll { path.contains($0) }
            return .status(204)
        }
        let rows = state.failedJobs.map {
            """
            {"id": "\($0)", "attributes": {"job_type": "\($0 == "1" ? "thumbnail" : "restore")",
             "title": "\($0 == "1" ? "Receipt for the washing machine" : "Backup of the autumn")",
             "error": "The file could not be read: unexpected end of the data after 48 kB of 2.1 MB",
             "retryable": \($0 == "1"), "failed_at": "2026-12-24T18:2\($0):00Z"}}
            """
        }
        return .json(#"{"data": [\#(rows.joined(separator: ","))], "meta": {"total": \#(rows.count)}}"#)
    }

    private static let storage = """
        {"used_bytes": 61200000, "quota_bytes": 157286400,
         "breakdown": {"images": 41800000, "documents": 12400000, "other": 900000, "exports": 5300000, "trash": 800000}}
        """
}
