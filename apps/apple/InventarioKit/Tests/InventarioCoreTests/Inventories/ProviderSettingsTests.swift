import Foundation
import Testing

@testable import InventarioCore

@Suite(.timeLimit(.minutes(5)))
struct ProviderSettingsTests {
    private static let settings = """
        {"data":{"allowed":true,"mode":"inherit","source":"server","revision":19,"providers":[
          {"id":"one","model":"small","kind":"openai","api_key_hint":"xyz","effort":"minimal"},
          {"id":"two","model":"large","kind":"anthropic","base_url":"https://example.org"},
          {"id":"three","model":"medium","kind":"openai"}
        ]}}
        """

    private func service(_ server: StubServer) throws -> ProviderService {
        ProviderService(try Connection.sample(server), inventory: .sample("home"))
    }

    @Test
    func tenantSettingsKeepTheSwitchAndRespectTheOperatorsRole() async throws {
        let server = try await StubServer { _ in
            .json("""
                {"data":{"tenant_providers_allowed":true,"groups_allowed":true,"revision":3,
                "mode":"inherit","source":"server","providers":[]}}
                """)
        }
        let connection = try Connection.sample(server)
        let view = ProviderService(connection, tenant: "company", editable: false)
        var settings = try await view.settings()
        #expect(settings.allowed && settings.groupsAllowed == true)
        #expect(try await view.documents() == nil)
        settings.groupsAllowed = false
        await #expect(throws: Failure.forbidden) { try await view.save(settings) }
        await #expect(throws: Failure.forbidden) { try await view.check(PhotoProvider(), in: settings) }
        _ = try await ProviderService(connection, tenant: "company", editable: true).save(settings)
        #expect(server.targets == [
            "GET /api/v1/admin/tenants/company/ai-vision", "PUT /api/v1/admin/tenants/company/ai-vision"
        ])
        let body = try JSONValue(json: server.sent(1).body)
        #expect(body["revision"] == 3)
        #expect(body["groups_allowed"] == false)
    }

    @Test
    func onlyTheTestedRowCarriesTheNewKey() async throws {
        let server = try await StubServer { request in
            request.method == "POST" ? .json(#"{"data":{"ok":true}}"#) : .json(Self.settings)
        }
        let service = try service(server)
        let settings = try await service.settings()
        var row = settings.providers[1]
        row.key = "sample"
        row.effort = .high
        guard case .saved(let saved) = try await service.check(row, in: settings) else {
            Issue.record("The tested row was refused")
            return
        }
        #expect(saved.providers[1].key.isEmpty)
        #expect(server.targets == [
            "GET /api/v1/groups/home/ai-vision", "POST /api/v1/groups/home/ai-vision/test",
            "PUT /api/v1/groups/home/ai-vision"
        ])
        let test = try JSONValue(json: server.sent(1).body)
        let body = try JSONValue(json: server.sent(2).body)
        #expect(body["revision"] == 19)
        #expect(body["mode"] == "custom")
        let rows = body["providers"].list
        try #require(rows.count == 3)
        #expect(rows[0]["api_key"] == "")
        #expect(rows[0]["api_key_hint"].isNull)
        #expect(rows[1] == test["provider"])
        #expect(rows[1]["api_key"] == "sample")
        #expect(rows[1]["effort"] == "high")
        #expect(rows[2]["id"] == "three")
    }

    @Test(arguments: ["auth", "timeout"])
    func aFailedTestNeverWrites(reason: String) async throws {
        let server = try await StubServer { request in
            if request.method == "GET" { return .json(Self.settings) }
            return .json(#"{"data":{"ok":false,"error":"\#(reason)"}}"#)
        }
        let service = try service(server)
        let settings = try await service.settings()
        switch try await service.check(settings.providers[0], in: settings) {
        case .refusedKey: #expect(reason == "auth")
        case .unavailable: #expect(reason == "timeout")
        case .saved: Issue.record("A failed test was saved")
        }
        #expect(server.targets.count == 2)
        #expect(server.targets.last == "POST /api/v1/groups/home/ai-vision/test")
    }

    @Test
    func promotionMovesOnePlaceAndAConflictDoesNotRetry() async throws {
        let server = try await StubServer { request in
            if request.method == "GET" { return .json(Self.settings) }
            return .status(409, #"{"errors":[{"code":"admin.tenant.ai_vision_conflict"}]}"#)
        }
        let service = try service(server)
        let settings = try await service.settings()
        let next = settings.promoting(settings.providers[2])
        #expect(next.providers.map(\.id) == ["one", "three", "two"])
        await #expect(throws: Failure.settingsChanged) { try await service.save(next) }
        #expect(server.requests.count == 2)
        var last = settings
        last.mode = .custom
        for provider in settings.providers { last = last.removing(provider) }
        #expect(last.mode == .inherit)
    }

    @Test
    func newProvidersRequireTheKeyAndRespectLimits() {
        var row = PhotoProvider()
        row.model = "model"
        #expect(!row.valid)
        row.key = "sample"
        #expect(row.valid)
        row.address = String(repeating: "a", count: 2049)
        #expect(!row.valid)
        row.address = ""
        row.model = String(repeating: "b", count: 101)
        #expect(!row.valid)
    }
}
