import Foundation
import Testing

@testable import InventarioApp
@testable import InventarioCore

struct UploadBatchTests {
    private let owner = DataOwner(scope: "one", account: "user")

    @Test
    func progressOnlyCountsRequestsForTheCurrentAccount() {
        let home = UploadTarget(owner: owner, inventory: "home")
        let away = UploadTarget(owner: DataOwner(scope: "two", account: "user"), inventory: "home")
        let first = Upload(target: home)
        let second = Upload(target: home)
        let other = Upload(target: away)
        var state = UploadQueue.State()
        state.uploads = [first, second, other, Upload(target: home)]
        state.continuing = [first.id, second.id, other.id]
        var batch = UploadBatch()
        batch.update(state, owner: owner)
        #expect(batch.total == 2)
        #expect(batch.pending == [first.id, second.id])

        state.uploads.removeFirst()
        state.continuing.remove(first.id)
        batch.update(state, owner: owner)
        #expect(batch.total == 2)
        #expect(batch.pending == [second.id])
        #expect(!batch.failed)

        state.uploads[0] = Upload(id: second.id, target: home, failure: .network)
        state.continuing.remove(second.id)
        batch.update(state, owner: owner)
        #expect(batch.pending.isEmpty)
        #expect(batch.failed)
    }

    @Test
    func aPausedFileOffersRetryAndDoesNotClaimANetworkFailure() throws {
        let file = Upload(target: UploadTarget(owner: owner, inventory: "home"), paused: true)
        #expect(file.needsAttention)
        #expect(file.note() == .Uploads.uploadPaused)
        #expect(file.failure == nil)
    }
}
