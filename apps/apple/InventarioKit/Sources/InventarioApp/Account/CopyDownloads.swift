import InventarioCore
import SwiftUI

/// What the page with the copies of the personal data asks the server for.
protocol CopyService: Sendable {
    func personalCopies() async throws -> PersonalCopyList
    func requestPersonalCopy() async throws
    func download(_ copy: PersonalCopy, to file: URL) async throws
}

extension Connection: CopyService {}

/// Brings an archive to the device, one at a time. It belongs to the signed-in person and not to a page, so a large
/// archive arrives also while they look at something else.
@Observable
final class CopyDownloads {
    /// The archive that is on its way.
    private(set) var current: PersonalCopy.ID?
    /// Why the last one did not arrive.
    private(set) var failure: (copy: PersonalCopy.ID, failure: Failure)?
    /// It waits until the person has chosen a place for it.
    private(set) var arrived: URL?
    /// Whether the page is in sight, which asks for the place at once.
    var isPageInSight = false
    /// Runs when an archive arrives while the page is not in sight.
    @ObservationIgnored var onArrival: () -> Void = {}
    @ObservationIgnored private let service: any CopyService
    /// The folder of the account for these archives. No backup has it, and it goes away with the sign-out.
    @ObservationIgnored private let folder: () throws -> URL

    init(_ service: any CopyService, folder: @escaping () throws -> URL) {
        self.service = service
        self.folder = folder
        // The app can have ended before the person has chosen a place.
        _ = try? emptyFolder()
    }

    func start(_ copy: PersonalCopy) {
        guard current == nil else { return }
        current = copy.id
        failure = nil
        Task { await download(copy) }
    }

    private func download(_ copy: PersonalCopy) async {
        do {
            let folder = try emptyFolder()
            let file = folder.appending(path: copy.fileName)
            try await service.download(copy, to: file)
            arrived = file
            current = nil
            if !isPageInSight { onArrival() }
        } catch {
            current = nil
            failure = (copy.id, error as? Failure ?? .unexpected)
        }
    }

    /// The person has saved the archive, or does not want it.
    func finish() {
        arrived = nil
        _ = try? emptyFolder()
    }

    /// The archive has everything about the person, so one that was left over goes at the next occasion.
    private func emptyFolder() throws -> URL {
        let folder = try folder()
        for file in try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil) {
            try FileManager.default.removeItem(at: file)
        }
        return folder
    }
}

/// Asks where to put an archive that has arrived, as long as the page is in sight. The system moves the file. An
/// exporter would leave copies of it in the folders of the app, also after a sign-out.
struct CopyPlaceQuestion: ViewModifier {
    let downloads: CopyDownloads
    let onSaved: () -> Void

    func body(content: Content) -> some View {
        content
            .onAppear { downloads.isPageInSight = true }
            .onDisappear { downloads.isPageInSight = false }
            .fileMover(
                isPresented: Binding { downloads.isPageInSight && downloads.arrived != nil } set: { _ in },
                file: downloads.arrived
            ) { result in
                downloads.finish()
                if case .success = result { onSaved() }
            } onCancellation: {
                downloads.finish()
            }
    }
}
