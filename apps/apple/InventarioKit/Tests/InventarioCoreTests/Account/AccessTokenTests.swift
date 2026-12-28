import Foundation
import Testing

@testable import InventarioCore

@Suite(.timeLimit(.minutes(5)))
struct AccessTokenTests {
    /// A day in Prague, where the next one begins an hour before it does in Greenwich.
    private static let calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/Prague") ?? .gmt
        return calendar
    }()
    private static let day = calendar.date(from: DateComponents(year: 2027, month: 3, day: 27, hour: 15))

    private func body(of token: NewAccessToken) async throws -> String {
        let server = try await StubServer { _ in .status(201, #"{"token": {}, "secret": "made-up"}"#) }
        let secret = try await Connection.sample(server).create(token, calendar: Self.calendar)
        #expect(secret == TokenSecret(text: "made-up"))
        #expect(server.targets == ["POST /api/v1/users/me/api-tokens"])
        return try server.sent(0).text
    }

    @Test
    func aTokenForTheInboxNamesItsInventory() async throws {
        let body = try await body(of: NewAccessToken(
            name: " Scanner ", scope: .intake, inventory: "home", lastDay: Self.day, password: Secret("Password1"),
            code: Secret("123456")
        ))

        #expect(body == """
            {"name":"Scanner","scope":"intake","group_id":"home","expires_at":"2027-03-27T23:00:00Z",\
            "current_password":"Password1","totp_code":"123456"}
            """)
    }

    @Test
    func aBackupCodeKeepsItsLettersAndItsSeparator() async throws {
        let code = try #require(Secret(verificationCode: " ab12-cd34 "))
        let body = try await body(of: NewAccessToken(
            name: "Scanner", scope: .readOnly, inventory: nil, lastDay: nil, password: nil, code: code
        ))
        #expect(body == #"{"name":"Scanner","scope":"read_only","backup_code":"ab12-cd34"}"#)
    }

    @Test
    func anIncompleteCodeCannotBeSent() {
        #expect(Secret(verificationCode: " 12-345 ") == nil)
        #expect(Secret(verificationCode: "123 456") == Secret("123456"))
        #expect(Secret(verificationCode: "12345678") == Secret("12345678"))
    }

    /// The clocks change in the night after the 27th, and the day after is an hour shorter.
    @Test
    func theLastDayEndsInTheTimeZoneOfTheDevice() async throws {
        let sunday = Self.day.flatMap { Self.calendar.date(byAdding: .day, value: 1, to: $0) }
        let body = try await body(of: NewAccessToken(
            name: "Script", scope: .readOnly, inventory: nil, lastDay: sunday, password: nil, code: nil
        ))

        #expect(body == #"{"name":"Script","scope":"read_only","expires_at":"2027-03-28T22:00:00Z"}"#)
    }

    @Test
    func anotherScopeSendsNoInventory() async throws {
        let body = try await body(of: NewAccessToken(
            name: "Script", scope: .readWrite, inventory: "home", lastDay: nil, password: nil, code: nil
        ))

        #expect(body == #"{"name":"Script","scope":"read_write"}"#)
    }

    @Test
    func aTokenOfTheListHasNoSecret() async throws {
        let server = try await StubServer { _ in
            .json("""
                {"tokens": [
                  {"id": "1", "name": "Script", "scope": "read_only", "expires_at": "2027-01-01T00:00:00Z",
                   "expired": false, "last_used_at": "2026-12-24T10:15:00.123456Z"},
                  {"id": "2", "name": "Old", "scope": "all", "expired": true, "group_id": "home"}
                ]}
                """)
        }

        let tokens = try await Connection.sample(server).accessTokens()

        #expect(tokens.map(\.scope) == [.readOnly, nil])
        #expect(tokens.map(\.hasExpired) == [false, true])
        #expect(tokens.map(\.inventory) == [nil, "home"])
        #expect(tokens[0].expires == Date(timeIntervalSince1970: 1_798_761_600))
        #expect(tokens[0].lastUse != nil)
        #expect(tokens[1].lastUse == nil)
    }
}
