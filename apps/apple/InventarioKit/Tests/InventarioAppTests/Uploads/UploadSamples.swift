import Foundation
import Synchronization
import Testing

@testable import InventarioApp
@testable import InventarioCore

/// An open inventory whose files go to nobody: the test says what happens to each of them.
@MainActor
struct SampleUploads {
    let uploads: Uploads
    let queue: UploadQueue
    let workspace: Workspace
    private let device = Device()

    var target: UploadTarget { workspace.target("1") }

    /// `answers` are for the first files. Nil is for one that arrives. A file without an answer arrives, too.
    init(_ answers: Failure?..., service: StubInventories = StubInventories()) async throws {
        let session = Session(
            account: Account(id: "one", name: "Made-up Person", email: "person@example.org"),
            access: Secret("access"), refresh: nil, csrf: nil, expiresAt: .distantFuture
        )
        let store = MemorySessionStore(
            SavedConnection(endpoint: try Endpoint("home.example"), scope: "scope", session: session)
        )
        let connections = Connections(plane: .inventory, client: AppClient(device: .iPhone), store: store)
        try await connections.restore()
        let active = try #require(await connections.active)
        let rest = Mutex(answers)
        queue = UploadQueue(
            connections, folders: device.folders, clock: ContinuousClock(),
            send: { _, _, _ in
                let failure = rest.withLock { $0.isEmpty ? nil : $0.removeFirst() }
                if let failure { throw UploadProblem(failure: failure) }
            }
        )
        uploads = Uploads(queue)
        workspace = Workspace(
            .sample("home"), among: [], active: active, owner: try #require(active.owner), service: service
        )
    }

    /// Adds one file and waits until something has happened to it.
    func send(to target: UploadTarget? = nil) async {
        _ = await queue.take([.sample()], to: target ?? self.target, names: .shown)
        await queue.settled()
    }
}

extension PickedFile {
    static func sample() -> PickedFile {
        PickedFile(isPhoto: true) { file in
            try Data("picture".utf8).write(to: file)
            return .init(name: "Bike.jpg", mimeType: "image/jpeg")
        }
    }
}
