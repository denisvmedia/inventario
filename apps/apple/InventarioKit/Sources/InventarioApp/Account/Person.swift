import CoreGraphics
import Foundation
import InventarioCore
import Observation

/// What the pages about the person ask the server for.
protocol PersonService: Sendable {
    func profile() async throws -> AccountProfile
    func save(_ change: ProfileChange) async throws
    func photo() async throws -> CGImage
    func setPhoto(_ picture: URL) async throws -> CGImage
    func removePhoto() async throws
    func changePassword(from old: Secret?, to new: Secret) async throws
    func deleteAccount(password: Secret?) async throws
}

extension Connection: PersonService {}

/// The signed-in person as the server knows them now. The shell, the settings and the pages of the account share it,
/// so that a new photo is everywhere at once.
@Observable
final class Person {
    /// Nil until the server has answered.
    private(set) var profile: AccountProfile?
    /// Nil also for a person who has none.
    private(set) var photo: CGImage?
    /// Why the last answer is missing.
    private(set) var failure: Failure?
    /// Goes on when the person leaves the page that has begun it.
    let downloads: CopyDownloads
    @ObservationIgnored private let service: any PersonService
    /// Counts the requests and the changes. An answer from before a change would bring the old photo back.
    @ObservationIgnored private var state = 0

    init(_ service: any PersonService, downloads: CopyDownloads) {
        self.service = service
        self.downloads = downloads
    }

    func load() async {
        state += 1
        let start = state
        do {
            let new = try await service.profile()
            guard start == state else { return }
            (profile, failure) = (new, nil)
            guard new.hasPhoto else { return photo = nil }
            // Without the photo there are the initials, so its failure says nothing.
            if let picture = try? await service.photo(), start == state { photo = picture }
        } catch {
            if start == state, let failure = error as? Failure { self.failure = failure }
        }
    }

    func save(_ change: ProfileChange) async throws {
        try await service.save(change)
        await load()
    }

    func setPhoto(_ picture: URL) async throws {
        let new = try await service.setPhoto(picture)
        state += 1
        photo = new
        await load()
    }

    func removePhoto() async throws {
        try await service.removePhoto()
        state += 1
        photo = nil
        await load()
    }
}
