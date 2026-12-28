import Foundation
import Testing

@testable import InventarioCore

@Suite(.timeLimit(.minutes(5)))
struct InventorySettingsCallsTests {
    private let home = Inventory.sample("home", role: .admin)

    /// A server that answers every request with `answer`.
    private func server(_ answer: Reply) async throws -> StubServer { try await StubServer { _ in answer } }

    // MARK: - Name, sections and the ways out

    /// The server empties a field that is missing, so each goes with every change.
    @Test
    func theDetailsAreSentTogether() async throws {
        let server = try await server(
            .json(#"{"data": {"id": "home", "attributes": {"name": "House", "slug": "home", "icon": "🏠"}}}"#)
        )
        let details = try #require(InventoryDetails(name: " House ", description: "", icon: "🏠"))

        let new = try await Connection.sample(server).save(details, of: home)

        #expect(server.targets == ["PATCH /api/v1/groups/home"])
        #expect(try server.sent(0).text == """
            {"data":{"type":"groups","attributes":{"name":"House","description":"","icon":"🏠"}}}
            """)
        #expect(new.name == "House")
        // The answer does not have it.
        #expect(new.role == .admin)
        #expect(InventoryDetails(name: " ", description: "", icon: "") == nil)
    }

    @Test
    func theServerGetsAllHiddenSections() async throws {
        let server = try await server(
            .json(#"{"data": {"id": "home", "attributes": {"slug": "home", "hidden_sections": ["loans"]}}}"#)
        )

        let new = try await Connection.sample(server).hide([.loans, .warranties], of: home)

        #expect(server.targets == ["PUT /api/v1/groups/home/hidden-sections"])
        #expect(try server.sent(0).text == """
            {"data":{"type":"groups","attributes":{"hidden_sections":["warranties","loans"]}}}
            """)
        // What the server says counts, not what was asked.
        #expect(new.hiddenSections == [.loans])
        #expect(new.role == .admin)
    }

    @Test(arguments: [("group.last_owner", Failure.lastOwner), ("group.last_member", .lastMember)])
    func theLastOneCannotLeave(code: String, failure: Failure) async throws {
        let server = try await server(.status(422, #"{"errors": [{"code": "\#(code)"}]}"#))

        await #expect(throws: failure) { try await Connection.sample(server).leave(home) }
        #expect(server.targets == ["POST /api/v1/groups/home/leave"])
    }

    @Test
    func whoeverIsNoMemberAnymoreHasLeft() async throws {
        let server = try await server(.status(404, #"{"errors": [{"code": "group.member_not_found"}]}"#))

        try await Connection.sample(server).leave(home)
    }

    @Test
    func aDeletionCarriesTheNameAndThePassword() async throws {
        let server = try await server(.status(204))

        try await Connection.sample(server).delete(home, password: Secret("Password1"))

        #expect(server.targets == ["DELETE /api/v1/groups/home"])
        #expect(try server.sent(0).text == #"{"confirm_word":"home","password":"Password1"}"#)
    }

    /// The server has the same answer for a wrong password and for a wrong name.
    @Test(arguments: [("home", Failure.wrongPassword), ("house", .invalidFields)])
    func aRefusedDeletionSaysWhatIsWrong(name: String, failure: Failure) async throws {
        let server = try await StubServer { request in
            if request.method == "DELETE" { return .status(422, #"{"errors": [{"status": "Unprocessable"}]}"#) }
            return .json(
                """
                {"data": [{"id": "home", "attributes": {"name": "\(name)", "slug": "home"}}], "meta": {"groups": 1}}
                """
            )
        }

        await #expect(throws: failure) {
            try await Connection.sample(server).delete(home, password: Secret("Password1"))
        }
    }

    @Test
    func anInventoryThatIsBeingDeletedNeedsNoSecondDeletion() async throws {
        let server = try await server(.status(422, #"{"errors": [{"code": "group.not_active"}]}"#))

        try await Connection.sample(server).delete(home, password: Secret("Password1"))
    }

    @Test(arguments: [
        ("Bob's flat", "Bob’s flat", true), ("Bob’s flat", "Bob's flat", true), ("Home", " Home ", true),
        ("The \"den\"", "The «den»", true), ("A -- B", "A — B", true), ("Žižkov", "Z\u{30C}iz\u{30C}kov", true),
        ("Home", "home", false), ("Home", "Hom", false), ("Home", "", false), ("Žižkov", "Zizkov", false)
    ])
    func theNameIsComparedAsAPersonTypesIt(name: String, typed: String, isSame: Bool) {
        #expect(Inventory.sample(name).hasName(typed) == isSame)
    }

    // MARK: - Members

    @Test
    func theMembersHaveTheirRoles() async throws {
        let server = try await server(.json("""
            {"data": [
              {"id": "m1", "attributes": {"member_user_id": "u1", "role": "owner",
               "user": {"id": "u1", "name": "Made-up Person", "email": "person@example.org"}}},
              {"id": "m2", "attributes": {"member_user_id": "u2", "role": "guest"}}
            ]}
            """))

        let members = try await Connection.sample(server).members(of: home)

        #expect(server.targets == ["GET /api/v1/groups/home/members"])
        #expect(members.map(\.id) == ["u1", "u2"])
        #expect(members.map(\.role) == [.owner, nil])
        #expect(members[0].account.email == "person@example.org")
    }

    @Test
    func aMemberGetsAnotherRoleOrGoes() async throws {
        let server = try await server(.json("{}"))
        let connection = try Connection.sample(server)

        try await connection.give(.viewer, to: "u2", in: home)
        try await connection.remove("u2", from: home)

        #expect(server.targets == ["PATCH /api/v1/groups/home/members/u2", "DELETE /api/v1/groups/home/members/u2"])
        #expect(try server.sent(0).text == #"{"data":{"type":"memberships","attributes":{"role":"viewer"}}}"#)
    }

    @Test(arguments: [
        (nil, #"{"role":"admin"}"#), (" new@example.org ", #"{"role":"admin","email":"new@example.org"}"#)
    ])
    func anInvitationHasAnAddressOnlyIfTheServerSendsIt(email: String?, attributes: String) async throws {
        let server = try await server(.status(201, """
            {"data": {"id": "i1", "attributes": {"token": "made-up-token-0123456789", "role": "admin",
             "invitee_email": null, "expires_at": "2026-12-27T10:15:00Z"}}}
            """))

        let invitation = try await Connection.sample(server).invite(as: .admin, email: email, to: home)

        #expect(server.targets == ["POST /api/v1/groups/home/invites"])
        #expect(try server.sent(0).text == #"{"data":{"type":"invites","attributes":\#(attributes)}}"#)
        #expect(invitation.email == nil)
        #expect(invitation.role == .admin)
        #expect(invitation.expires == Date(timeIntervalSince1970: 1_798_366_500))
    }

    /// The person who gets the link can enter it in the app, too.
    @Test
    func theLinkOfAnInvitationLeadsBackToItsToken() throws {
        let endpoint = try Endpoint("https://home.example/inventory")
        let token = "ewzB8W70oOVLkMI-TCAT8w"

        let link = try endpoint.site(["invite", token])

        #expect(link.absoluteString == "https://home.example/inventory/invite/ewzB8W70oOVLkMI-TCAT8w")
        #expect(endpoint.invitation(link.absoluteString) == token)
    }

    @Test
    func anInvitationIsSentAgainOrWithdrawn() async throws {
        let server = try await StubServer { $0.method == "DELETE" ? .status(404) : .json("{}") }
        let connection = try Connection.sample(server)

        try await connection.sendAgain("i1", to: home)
        // Somebody else has done it already.
        try await connection.withdraw("i1", to: home)

        #expect(
            server.targets == [
                "POST /api/v1/groups/home/invites/i1/resend", "DELETE /api/v1/groups/home/invites/i1"
            ]
        )
    }

    // MARK: - Storage, collection set and failed jobs

    @Test
    func theStorageHasItsPartsAndMaybeALimit() async throws {
        let server = try await server(.json("""
            {"used_bytes": 300, "quota_bytes": 200,
             "breakdown": {"images": 100, "documents": 80, "other": 60, "exports": 40, "trash": 20}}
            """))

        let use = try await Connection.sample(server).storageUse(of: home)

        #expect(server.targets == ["GET /api/v1/g/home/storage-usage"])
        #expect(StorageUse.Part.allCases.map(use.bytes) == [100, 80, 60, 40, 20])
        // The bar has no more room.
        #expect(use.share == 1)
        for quota in [nil, 0] { #expect(StorageUse(used: 1, quota: quota, parts: [:]).share == nil) }
        #expect(StorageUse(used: 50, quota: 200, parts: [:]).share == 0.25)
    }

    private static let set = """
        {"data": {"id": "collection", "attributes": {"complete": false, "item_types": [
          {"key": "coins", "name": "Coins", "state": "added", "item_type_id": "t1", "removable": true},
          {"key": "books", "name": "My books", "state": "own", "item_type_id": "t2", "removable": false},
          {"key": "art", "name": "Art", "state": "missing", "removable": false},
          {"key": "cards", "name": "Cards", "state": "taken", "removable": false}
        ], "custom_fields": [
          {"key": "signed", "name": "Signed", "state": "added", "custom_field_id": "f1", "removable": true}
        ]}}}
        """

    /// The server refuses a deletion without the ids of what the person has read in the question.
    @Test
    func theUnusedTypesAndFieldsAreDeletedByTheirIds() async throws {
        let server = try await server(.json(Self.set))
        let connection = try Connection.sample(server)

        let set = try await connection.collectionSet(of: home)
        _ = try await connection.addCollectionSet(to: home)
        _ = try await connection.removeUnused(of: set, from: home)

        #expect(set.types.map(\.isPresent) == [true, true, false, false])
        #expect(set.kept.isEmpty)
        #expect(set.types.map(\.isTaken) == [false, false, false, true])
        #expect(set.types.map(\.isUnused) == [true, false, false, false])
        #expect(!set.isComplete)
        #expect(server.targets == ["GET", "POST", "DELETE"].map { "\($0) /api/v1/groups/home/collection-set" })
        #expect(try server.sent(2).text == """
            {"data":{"type":"item_sets","attributes":{"item_type_ids":["t1"],"custom_field_ids":["f1"]}}}
            """)
    }

    @Test
    func removingTheSetReportsEntriesThatBecameUsedAndConflictsWithRenamedFields() async throws {
        let server = try await server(.json("""
            {"data":{"attributes":{"complete":false,"item_types":[],"custom_fields":[
                {"key":"signed","name":"Signed","state":"taken"}
            ]}},"meta":{"kept_item_types":["Books"],"kept_custom_fields":["Edition","Format"]}}
            """))
        let connection = try Connection.sample(server)
        let set = CollectionSet(
            isComplete: true, types: [.init(id: "books", name: "Books", isPresent: true, removable: "t1")],
            fields: [
                .init(id: "edition", name: "Edition", isPresent: true, removable: "f1"),
                .init(id: "format", name: "Format", isPresent: true, removable: "f2")
            ]
        )
        let result = try await connection.removeUnused(of: set, from: home)
        #expect(result.kept == ["Books", "Edition", "Format"])
        #expect(result.fields.first?.isTaken == true)
        #expect(result.fields.first?.isPresent == false)
    }

    @Test
    func aFailedJobIsStartedAgainByItsKind() async throws {
        let server = try await StubServer { request in
            guard request.method == "GET" else { return .status(204) }
            return .json("""
                {"data": [{"id": "j1", "attributes": {"job_type": "thumbnail", "title": "Receipt",
                 "error": "no space left", "retryable": true, "failed_at": "2026-12-24T10:15:00Z"}}],
                 "meta": {"total": 1}}
                """)
        }
        let connection = try Connection.sample(server)

        let job = try #require(try await connection.failedJobs(of: home).first)
        try await connection.retry(job, of: home)

        #expect(job.title == "Receipt")
        #expect(job.canRetry)
        #expect(job.time != nil)
        #expect(server.targets.last == "POST /api/v1/g/home/failed-jobs/thumbnail/j1/retry")
    }
}
