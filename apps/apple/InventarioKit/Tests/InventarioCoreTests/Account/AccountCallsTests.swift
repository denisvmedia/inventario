import Foundation
import Testing

@testable import InventarioCore

@Suite(.timeLimit(.minutes(5)))
struct AccountCallsTests {
    private static let user = """
        {"id": "user", "name": "New name", "email": "person@example.org", "has_password": false,
         "avatar_path": "a.jpg", "default_group_id": "home"}
        """

    // MARK: The profile

    @Test
    func theProfileTellsWhatTheSessionDoesNot() async throws {
        let server = try await StubServer { _ in .json(Self.user) }

        let profile = try await Connection.sample(server).profile()

        #expect(profile.account.name == "New name")
        #expect(!profile.hasPassword)
        #expect(profile.hasPhoto)
        #expect(profile.defaultInventory == "home")
    }

    @Test
    func anAccountWithoutAPhotoAndAChoiceHasNeither() async throws {
        let answer = #"{"id": "user", "avatar_path": null, "default_group_id": null, "has_password": true}"#
        let server = try await StubServer { _ in .json(answer) }

        let profile = try await Connection.sample(server).profile()

        #expect(profile.hasPassword)
        #expect(!profile.hasPhoto)
        #expect(profile.defaultInventory == nil)
    }

    /// The server refuses an empty inventory, and a field that is not there stays as it is.
    @Test(arguments: [
        (ProfileChange(name: " New name "), #"{"name":"New name"}"#),
        (ProfileChange(defaultInventory: "home"), #"{"default_group_id":"home"}"#),
        (ProfileChange(name: "A", defaultInventory: "home"), #"{"name":"A","default_group_id":"home"}"#)
    ])
    func onlyWhatHasChangedIsSent(change: ProfileChange, body: String) async throws {
        let server = try await StubServer { _ in .json(Self.user) }

        try await Connection.sample(server).save(change)

        #expect(server.targets == ["PUT /api/v1/auth/me"])
        #expect(try server.sent(0).text == body)
    }

    @Test
    func aNewNameIsStoredWithTheSession() async throws {
        let server = try await StubServer { _ in .json(Self.user) }
        let store = TestStore()
        let connections = try await Connections.sample(server, store: store)

        try await connections.connection.save(ProfileChange(name: "New name"))

        #expect(await connections.active?.account?.name == "New name")
        #expect(store.read()?.session?.account.name == "New name")
        #expect(store.read()?.session?.refresh == Secret("refresh-A"))
    }

    // MARK: Deleting the account

    @Test(arguments: [(Secret("Password1"), #"{"password":"Password1"}"#), (nil, "{}")])
    func onlyAnAccountWithAPasswordSendsOne(password: Secret?, body: String) async throws {
        let server = try await StubServer { _ in .status(204) }

        try await Connection.sample(server).deleteAccount(password: password)

        #expect(server.targets == ["DELETE /api/v1/auth/me"])
        #expect(try server.sent(0).text == body)
        #expect(try server.sent(0)["Content-Type"] == "application/json")
    }

    // MARK: The second step

    @Test(arguments: [
        (#"{"state": "none", "backup_codes_remaining": 0}"#, TwoStepStatus.off),
        (#"{"state": "pending", "backup_codes_remaining": 0}"#, .off),
        (#"{"state": "active", "backup_codes_remaining": 7}"#, .active(backupCodes: 7))
    ])
    func aSetupThatWasNotFinishedIsOff(answer: String, status: TwoStepStatus) async throws {
        let server = try await StubServer { _ in .json(answer) }

        #expect(try await Connection.sample(server).twoStepStatus() == status)
    }

    @Test
    func theSetupHasAnAddressForAnAuthenticatorApp() async throws {
        let server = try await StubServer { _ in
            .json(#"{"secret": "KEY", "qr_code_url": "otpauth://totp/Inventario:person?secret=KEY"}"#)
        }

        let setup = try await Connection.sample(server).setUpTwoStep()

        #expect(setup.key == "KEY")
        #expect(setup.address.absoluteString == "otpauth://totp/Inventario:person?secret=KEY")
    }

    @Test(arguments: ["https://example.org", "", "tel:123"])
    func anotherAddressIsNotOpened(address: String) async throws {
        let server = try await StubServer { _ in .json(#"{"secret": "KEY", "qr_code_url": "\#(address)"}"#) }

        await #expect(throws: Failure.unexpected) { try await Connection.sample(server).setUpTwoStep() }
    }

    @Test
    func aCodeBringsTheBackupCodes() async throws {
        let server = try await StubServer { _ in .json(#"{"backup_codes": ["aaaa", "bbbb"]}"#) }
        let connection = try Connection.sample(server)

        let first = try await connection.turnOnTwoStep(code: Secret("123456"))
        let second = try await connection.newBackupCodes(code: Secret("654321"))

        #expect(first.text == "aaaa\nbbbb")
        #expect(second.list == ["aaaa", "bbbb"])
        #expect(server.targets == ["POST /api/v1/auth/mfa/verify", "POST /api/v1/auth/mfa/regenerate-backup-codes"])
        #expect(try server.sent(0).text == #"{"code":"123456"}"#)
    }

    @Test
    func aWrongCodeSaysSo() async throws {
        let server = try await StubServer { _ in .status(422, "Invalid code") }

        await #expect(throws: Failure.wrongCode) {
            try await Connection.sample(server).turnOnTwoStep(code: Secret("123456"))
        }
    }

    // MARK: Devices

    @Test
    func thisDeviceIsTheFirst() async throws {
        let server = try await StubServer { _ in
            .json("""
                {"sessions": [
                  {"id": "1", "user_agent": "okhttp/5", "created_at": "2026-12-20T10:00:00Z",
                   "ip_address": "192.0.2.1"},
                  {"id": "2", "user_agent": "Inventario/1.0 (iPhone; iOS 27.2)", "is_current": true}
                ]}
                """)
        }

        let devices = try await Connection.sample(server).devices()

        #expect(devices.map(\.id) == ["2", "1"])
        #expect(devices.map(\.isThisOne) == [true, false])
        #expect(devices.map(\.name) == ["Inventario, iPhone", "Inventario Android"])
        #expect(devices[1].signedIn == Date(timeIntervalSince1970: 1_797_760_800))
        #expect(devices[1].address == "192.0.2.1")
    }

    @Test
    func theOthersAreSignedOutAndThisOneStays() async throws {
        let server = try await StubServer { _ in .status(204) }
        let connection = try Connection.sample(server)

        try await connection.signOut("1")
        try await connection.signOutOthers(keeping: "2")

        #expect(server.targets == ["DELETE /api/v1/users/me/sessions/1", "DELETE /api/v1/users/me/sessions?keep_id=2"])
    }

    @Test
    func aDeviceThatHasSignedOutIsNoFailure() async throws {
        let server = try await StubServer { _ in .status(404) }

        try await Connection.sample(server).signOut("1")
    }

    @Test
    func anEventIsNamedAfterItsOutcome() async throws {
        let outcomes = [
            "ok", "bad_password", "bad_mfa", "mfa_required", "account_locked", "account_disabled", "email_not_verified",
            "tenant_mismatch", "mfa_admin_reset", "identity_linked", "new"
        ]
        let rows = outcomes.map { #"{"id": "\#($0)", "outcome": "\#($0)"}"# }.joined(separator: ",")
        let server = try await StubServer { _ in .json(#"{"events": [\#(rows)]}"#) }

        let events = try await Connection.sample(server).signInHistory()

        #expect(events.map(\.kind) == [
            .signedIn, .wrongPassword, .wrongCode, .codeAsked, .locked, .notActive, .emailUnconfirmed,
            .otherOrganization, .twoStepReset, .accountConnected, .unknown
        ])
    }
}
