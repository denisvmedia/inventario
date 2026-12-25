import Foundation
import Testing

@testable import InventarioCore

@Suite(.timeLimit(.minutes(5)))
struct InventoryCallsTests {
    private let home = Inventory.sample("home")

    @Test
    func aListIsReadToItsEnd() async throws {
        let server = try await StubServer { request in
            let isFirst = request.target.contains("page=1&")
            let rows = (isFirst ? 0..<100 : 100..<130).map { #"{"id": "\#($0)", "attributes": {"name": "\#($0)"}}"# }
            return .json(#"{"data": [\#(rows.joined(separator: ","))], "meta": {"areas": 130}}"#)
        }

        let areas = try await Connection.sample(server).areas(of: home)

        #expect(areas.map(\.name) == (0..<130).map(String.init))
        #expect(
            server.targets == [
                "GET /api/v1/g/home/areas?page=1&per_page=100", "GET /api/v1/g/home/areas?page=2&per_page=100"
            ]
        )
    }

    /// Rows can go away between two pages.
    @Test
    func anEmptyPageEndsAList() async throws {
        let server = try await StubServer { _ in .json(#"{"data": [], "meta": {"locations": 3}}"#) }

        #expect(try await Connection.sample(server).locations(of: home).isEmpty)
        #expect(server.requests.count == 1)
    }

    @Test
    func anInventoryHasTheRoleOfTheAccount() async throws {
        let server = try await StubServer { _ in
            .json(
                """
                {"data": [{"id": "1", "type": "groups", "attributes":
                 {"name": "Home", "slug": "home", "group_currency": "CZK", "current_user_role": "viewer"}}],
                 "meta": {"groups": 1}}
                """
            )
        }

        let inventory = try #require(try await Connection.sample(server).inventories().first)

        #expect(inventory.name == "Home")
        #expect(inventory.currency == "CZK")
        #expect(!inventory.canWrite)
    }

    @Test(arguments: [(#"{"id": "user", "default_group_id": "1"}"#, "1" as String?), (#"{"id": "user"}"#, nil)])
    func theDefaultCanBeMissing(answer: String, id: String?) async throws {
        let server = try await StubServer { _ in .json(answer) }

        #expect(try await Connection.sample(server).defaultInventory() == id)
    }

    @Test
    func aNewInventoryIsSentAsThePersonEnteredIt() async throws {
        let server = try await StubServer { _ in
            .status(201, #"{"data": {"id": "1", "attributes": {"name": "Home", "slug": "home"}}}"#)
        }
        let new = try #require(
            NewInventory(name: " Home ", currency: "czk", description: "", icon: "🏠", hasCollectionSet: true)
        )

        let inventory = try await Connection.sample(server).create(new)

        #expect(inventory.slug == "home")
        let body = try JSONValue(json: server.sent(0).body)
        #expect(
            body == [
                "data": [
                    "type": "groups",
                    "attributes": [
                        "name": "Home", "group_currency": "CZK", "description": "", "icon": "🏠", "collection_set": true
                    ]
                ]
            ]
        )
    }

    @Test
    func aNewInventoryNeedsANameAndACurrency() {
        func new(_ name: String, _ currency: String) -> NewInventory? {
            NewInventory(name: name, currency: currency, description: "", icon: "", hasCollectionSet: false)
        }
        #expect(new("Home", "EUR") != nil)
        #expect(new(" ", "EUR") == nil)
        for currency in ["", "EU", "EURO", "E1R", "ČZK"] { #expect(new("Home", currency) == nil, "\(currency)") }
    }

    /// The server refuses an icon that is not in its list.
    @Test
    func theIconsAreThoseOfTheServer() throws {
        let icons = "../../../../../../../go/models/group_icons.go"
        let file = URL(filePath: #filePath).appending(path: icons).standardized
        let source = try String(contentsOf: file, encoding: .utf8)
        #expect(NewInventory.icons == source.matches(of: #/Emoji: "(.+?)"/#).map { String($0.1) })
    }

    @Test
    func aLocaleWithoutACurrencyGetsTheEuro() {
        #expect(CurrencyCode.usual(in: Locale(identifier: "cs_CZ")).text == "CZK")
        #expect(CurrencyCode.usual(in: Locale(identifier: "en")).text == "EUR")
    }

    @Test
    func anInvitationTellsWhereItLeads() async throws {
        let server = try await StubServer { _ in
            .json(
                """
                {"data": {"attributes":
                 {"group_name": "Office", "group_icon": "🏢", "used": false, "expired": true}}}
                """
            )
        }

        let invitation = try await Connection.sample(server).invitation("token")

        #expect(server.targets == ["GET /api/v1/invites/token"])
        #expect(invitation.name == "Office")
        #expect(invitation.isExpired)
        #expect(!invitation.isOpen)
    }

    @Test
    func acceptingAnInvitationNamesTheInventory() async throws {
        let server = try await StubServer { _ in .status(201, #"{"data": {"attributes": {"group_id": "7"}}}"#) }

        #expect(try await Connection.sample(server).accept(invitation: "token") == "7")
        #expect(server.targets == ["POST /api/v1/invites/token/accept"])
    }

    @Test
    func tagsComeWithTheirNumberOfItems() async throws {
        let server = try await StubServer { _ in
            .json(
                """
                {"data": [{"id": "1", "slug": "warm", "label": "Warm", "color": "red",
                 "meta": {"usage": {"commodities": 4, "files": 1}}}], "meta": {"tags": 1, "total": 1}}
                """
            )
        }

        let tag = try #require(try await Connection.sample(server).tags(of: home).first)

        #expect(tag.slug == "warm")
        #expect(tag.itemCount == 4)
        #expect(server.targets == ["GET /api/v1/g/home/tags?kind=commodity&include=usage&page=1&per_page=100"])
    }

    @Test
    func theInboxTellsHowManyEntriesWait() async throws {
        let server = try await StubServer { _ in .json(#"{"data": [], "meta": {"entries": 120}}"#) }

        #expect(try await Connection.sample(server).inboxCount(of: home) == 120)
    }
}
