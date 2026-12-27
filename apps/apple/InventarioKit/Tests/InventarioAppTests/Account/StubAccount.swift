import CoreGraphics
import Foundation
import Synchronization

@testable import InventarioApp
@testable import InventarioCore

/// The account of a person without a server. Every request is counted by its name, and a test can say what comes back.
nonisolated final class StubAccount: PersonService, TwoStepService, TokenService, CopyService {
    struct Answers {
        var failure: Failure?
        /// The failures of single requests, by the names of these.
        var refusals: [String: Failure] = [:]
        var profile = AccountProfile.sample()
        /// The width of the photo tells the pictures apart.
        var photo = 1
        var status = TwoStepStatus.off
        var archive = "archive"
        var requests: [String] = []
        /// Runs after a request is counted and before its answer.
        var beforeAnswer: (@Sendable (String) async -> Void)?
    }

    private let answers = Mutex(Answers())

    var requests: [String] { answers.withLock { $0.requests } }

    func change(_ body: (inout Answers) -> Void) { answers.withLock { body(&$0) } }

    /// The state from before the wait, as a server that is overtaken gives it.
    @discardableResult
    private func answer(_ request: String) async throws -> Answers {
        let now = answers.withLock { answers in
            answers.requests.append(request)
            return answers
        }
        await now.beforeAnswer?(request)
        if let failure = now.failure ?? now.refusals[request] { throw failure }
        return now
    }

    func profile() async throws -> AccountProfile { try await answer("profile").profile }
    func save(_ change: ProfileChange) async throws { try await answer("save") }
    func photo() async throws -> CGImage { try await .sample(width: answer("photo").photo) }
    func removePhoto() async throws { try await answer("remove photo") }
    func changePassword(from old: Secret?, to new: Secret) async throws { try await answer("password") }
    func deleteAccount(password: Secret?) async throws { try await answer("delete") }

    func setPhoto(_ picture: URL) async throws -> CGImage {
        try await answer("set photo")
        return .sample(width: 9)
    }

    func twoStepStatus() async throws -> TwoStepStatus { try await answer("status").status }
    func turnOnTwoStep(code: Secret) async throws -> BackupCodes { try await codes("turn on \(code.value)") }
    func newBackupCodes(code: Secret) async throws -> BackupCodes { try await codes("new codes \(code.value)") }

    func setUpTwoStep() async throws -> TwoStepSetup {
        try await answer("set up")
        return .sample
    }

    func turnOffTwoStep(password: Secret, code: Secret) async throws {
        try await answer("turn off \(password.value) \(code.value)")
    }

    func accessTokens() async throws -> [AccessToken] { [] }
    func deleteAccessToken(_ id: AccessToken.ID) async throws {}

    func create(_ token: NewAccessToken, calendar: Calendar) async throws -> TokenSecret {
        try await answer("token")
        return TokenSecret(text: "inv_secret")
    }

    private func codes(_ request: String) async throws -> BackupCodes {
        try await answer(request)
        return BackupCodes(["aaaa", "bbbb"])
    }

    func personalCopies() async throws -> PersonalCopyList { PersonalCopyList(copies: [], nextRequest: nil) }
    func requestPersonalCopy() async throws {}

    func download(_ copy: PersonalCopy, to file: URL) async throws {
        try Data(try await answer("download \(copy.id)").archive.utf8).write(to: file)
    }
}

extension AccountProfile {
    nonisolated static func sample(
        name: String = "Person", hasPassword: Bool = true, hasPhoto: Bool = false, inventory: Inventory.ID? = nil
    ) -> AccountProfile {
        AccountProfile(
            account: Account(id: "1", name: name, email: "person@example.org"), hasPassword: hasPassword,
            hasPhoto: hasPhoto, defaultInventory: inventory
        )
    }
}

extension TwoStepSetup {
    nonisolated static let sample = TwoStepSetup(address: URL(filePath: "/"), key: "KEY")
}

extension CGImage {
    nonisolated static func sample(width: Int) -> CGImage {
        let context = CGContext(
            data: nil, width: width, height: 1, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue
        )
        guard let picture = context?.makeImage() else { preconditionFailure("The system draws no picture") }
        return picture
    }
}

extension Submission {
    /// Waits for the request that is under way.
    func end() async {
        while isBusy { await Task.yield() }
    }
}
