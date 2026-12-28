import Foundation
import Testing

@testable import InventarioCore

/// Compares what the app declares with the description of the server in `go/docs/swagger.json`.
struct SwaggerContractTests {
    private static let package = URL(filePath: #filePath).appending(path: "../../../..").standardized
    private static let sources = package.appending(path: "Sources/InventarioCore")

    private let paths: JSONObject
    private let definitions: JSONObject

    init() throws {
        let file = Self.package.appending(path: "../../../go/docs/swagger.json").standardized
        let swagger = try JSONValue(json: Data(contentsOf: file))
        paths = swagger["paths"].object
        definitions = swagger["definitions"].object
    }

    private static func swiftFiles(in folder: URL) throws -> [String] {
        let files = try #require(FileManager.default.enumerator(at: folder, includingPropertiesForKeys: nil))
        return try files.compactMap { $0 as? URL }.filter { $0.pathExtension == "swift" }
            .map { try String(contentsOf: $0, encoding: .utf8) }
    }

    /// The operations are read from the sources, so that a new one is checked without a change here.
    private static func operations() throws -> [APIOperation] {
        let declaration = try Regex(
            #"APIOperation\(\s*\.(\w+),\s*"([^"]+)"\s*\)"#, as: (Substring, Substring, Substring).self
        )
        return try swiftFiles(in: sources.appending(path: "API/Operations")).flatMap { text in
            try text.matches(of: declaration).map { match in
                let method = try #require(HTTPMethod(rawValue: match.1.uppercased()))
                return Things.operation(method, String(match.2))
            }
        }
    }

    @Test
    func theServerHasEveryDeclaredOperation() throws {
        let operations = try Self.operations()
        let declared = try Self.swiftFiles(in: Self.sources.appending(path: "API/Operations"))
            .reduce(0) { $0 + $1.components(separatedBy: "APIOperation(").count - 1 }

        #expect(operations.count == declared, "An operation is not declared with literals")
        #expect(operations.contains(ServerInfo.featureFlags))
        #expect(operations.contains(OperatorSession.logout))
        for operation in operations {
            let known = paths[operation.path]?[operation.method.rawValue.lowercased()]
            #expect(known != nil && known?.isNull == false, "\(operation.method.rawValue) \(operation.path)")
        }
    }

    /// Every type that names a definition. A new one is missing here until it is added, and the next test says so.
    private let models: [any WireModel.Type] = [
        Account.self,
        Session.self,
        Inventory.self,
        ItemType.self,
        Attachment.self,
        Attachment.Link.self,
        FileLinks.self,
        FileDetails.self,
        ChangeResult.self,
        ItemCover.self,
        ItemPrices.self,
        ItemFields.self,
        NewAccount.Status.self,
        OperatorProfile.self,
        Location.self,
        Area.self,
        ItemTag.self,
        Seller.self,
        CustomField.self,
        SavedView.self,
        Invitation.self,
        ListedItem.self,
        Item.self,
        Item.Linked.self,
        LinkedDocument.self,
        ItemEvent.self,
        CareRecord.self,
        ActivityEntry.self,
        ActivityEntry.Subject.self,
        InboxEntry.self,
        ScanReview.self,
        ScanReview.Candidate.self,
        ScanReview.Unread.self,
        ArrivedFile.self,
        PlaceTotal.self,
        InventoryReport.self,
        ItemDraft.self,
        SignInProvider.self,
        ConnectedAccounts.self,
        AccountProfile.self,
        TwoStepStatus.self,
        TwoStepSetup.self,
        BackupCodes.self,
        Device.self,
        SignInEvent.self,
        AccessToken.self,
        Backup.self,
        BackupRestore.self,
        TrashEntry.self,
        PersonalCopy.self,
        PersonalCopyList.self,
        Member.self,
        SentInvitation.self,
        EmailSettings.self,
        StorageUse.self,
        CollectionSet.self,
        FailedJob.self
    ]

    @Test
    func everyModelIsCompared() throws {
        let name = try Regex(#"WireSchema\(\s*"([^"]+)""#, as: (Substring, Substring).self)
        let declared = try Self.swiftFiles(in: Self.sources).flatMap { $0.matches(of: name).map { String($0.1) } }

        #expect(Set(declared) == Set(models.flatMap { $0.schemas.map(\.name) }))
    }

    @Test
    func theServerHasEveryFieldThatAModelReads() throws {
        for schema in models.flatMap({ $0.schemas }) {
            let definition = try #require(definitions[schema.name], "\(schema.name)")
            let properties = definition["properties"].object
            #expect(!schema.fields.isEmpty)
            for field in schema.fields { #expect(properties[field] != nil, "\(schema.name)#\(field)") }
        }
    }

    @Test(arguments: [
        (ServerInfo.featureFlags, "apiserver.FeatureFlags"), (UserSession.login, "apiserver.LoginResponse"),
        (UserSession.verify, "apiserver.LoginResponse"), (UserSession.refresh, "apiserver.LoginResponse"),
        (OperatorSession.login, "apiserver.BackofficeLoginResponse"),
        (OperatorSession.verify, "apiserver.BackofficeLoginResponse"),
        (OperatorSession.refresh, "apiserver.BackofficeLoginResponse"),
        (OperatorSession.profile, "apiserver.BackofficeProfile"),
        (Registration.register, "apiserver.RegisterResponse")
    ])
    func anOperationAnswersWithTheDefinitionThatTheAppReads(operation: APIOperation, definition: String) throws {
        let answers = paths[operation.path]?[operation.method.rawValue.lowercased()]["responses"]

        #expect(answers?["200"]["schema"]["$ref"].text == "#/definitions/\(definition)")
    }

    @Test
    func theCheckOfAServerReadsFieldsThatExist() {
        let flags = definitions["apiserver.FeatureFlags"]?["properties"]

        #expect(flags?["public_scan"]["type"].text == "boolean")
        #expect(flags?["plans"]["type"].text == "boolean")
    }
}
