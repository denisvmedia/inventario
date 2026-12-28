import InventarioCore
import Testing

@testable import InventarioApp

struct BackupPollingTests {
    @Test
    func onlyUnfinishedJobsArePolled() async {
        var answers: [BackupState] = [.waiting, .preparing, .running, .done]
        var pauses: [Duration] = []
        let loader = PageLoader { answers.removeFirst() }
        func follow() async {
            await loader.followBackup(while: { loader.value?.isWorking == true }, pause: { pauses.append($0) })
        }
        await follow()
        #expect(pauses.isEmpty)
        await loader.load()
        await follow()
        #expect(loader.value == .done)
        #expect(pauses == [.seconds(2), .seconds(2), .seconds(2)])
    }

    @Test
    func aPullThatSeesTheEndStopsTheNextPoll() async {
        let loader = PageLoader<BackupState> {
            Issue.record("A completed job was polled")
            return .done
        }
        loader.take(.waiting)
        await loader.followBackup(
            while: { loader.value?.isWorking == true }, pause: { _ in loader.take(.done) }
        )
    }
}
