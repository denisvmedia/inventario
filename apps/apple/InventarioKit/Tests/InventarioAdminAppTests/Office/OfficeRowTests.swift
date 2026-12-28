import Foundation
import InventarioCore
import Testing

@testable import InventarioAdminApp

struct OfficeRowTests {
    @Test
    func onlyAnActiveUserWhoIsNotAnAdministratorCanBeOpened() throws {
        let eligible = try OfficeRow(["id": "u", "is_active": true, "is_system_admin": false])
        let waiting = try OfficeRow([
            "id": "u", "is_active": true, "is_system_admin": false, "awaits_email_confirmation": true
        ])
        #expect(eligible.canActAsUser)
        #expect(!waiting.canActAsUser)
        #expect(try !OfficeRow(["id": "u", "is_active": false, "is_system_admin": false]).canActAsUser)
        #expect(try !OfficeRow(["id": "u", "is_active": true, "is_system_admin": true]).canActAsUser)
        #expect(try !OfficeRow(["id": "u", "is_active": true]).canActAsUser)
    }

    @Test
    func inventoryMemberships() throws {
        let group = try OfficeRow(["id": "g1", "attributes": ["tenant_id": "t1", "status": "active"]])
        let member = try OfficeRow(["id": "m1", "member_user_id": "u1", "role": "owner"])
        #expect(group.tenantID == "t1")
        #expect(group.active)
        #expect(member["member_user_id"].text == "u1")
        #expect(Role(rawValue: member["role"].text) == .owner)
        #expect(throws: Failure.unexpected) { try OfficeRow(["attributes": ["name": "Bad row"]]) }
    }

    @Test
    func allKindsOfJobs() throws {
        #expect(JobKind.allCases.map(\.rawValue) == [
            "export", "import", "restore", "thumbnail", "intake", "currency-migration", "personal-data-export"
        ])
        for kind in JobKind.allCases {
            let job = try OfficeRow(["id": "j1", "job_type": .text(kind.rawValue)])
            #expect(job.jobTitle == String(localized: kind.title))
        }
        let parameters = ["tenantID": "", "type": "import", "dry_run": "true"].parameters
        #expect(parameters == [
            URLQueryItem(name: "dry_run", value: "true"), URLQueryItem(name: "type", value: "import")
        ])
    }

    @Test
    func waitingForConfirmationIsDifferentFromBeingBlocked() throws {
        let user = try OfficeRow([
            "id": "u1", "is_active": false, "awaits_email_confirmation": true, "is_system_admin": true
        ])
        #expect(user.waiting && user.systemAdmin)
        #expect(!user.blocked)
        let blocked = try OfficeRow(["id": "u2", "is_active": false])
        #expect(blocked.blocked && !blocked.waiting)
    }
}
