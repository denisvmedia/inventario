import CoreGraphics
import Testing

@testable import InventarioApp

/// The header of a list when another list takes its place.
@Suite(.timeLimit(.minutes(5)))
struct ScrollOffsetTests {
    private let offset = ScrollOffset()

    private func move(to value: CGFloat) { offset.move(to: value, height: 90) }

    @Test
    func aNewListHasTheHeaderAtTheTop() {
        move(to: 60)
        #expect(offset.value == 60)
        #expect(offset.room == 60)
        offset.reset()
        #expect(offset.value == 0)
        #expect(offset.room == 0)
        // SwiftUI tells it late, and it is not true any more.
        move(to: 48)
        #expect(offset.value == 0)
        #expect(offset.room == 0)
    }

    @Test
    func aScrollCountsAtOnce() {
        offset.reset()
        offset.resume()
        move(to: 48)
        #expect(offset.value == 48)
    }

    @Test
    func theHeaderFollowsAgainAfterAMoment() async throws {
        offset.reset()
        try await wait {
            move(to: 48)
            return offset.value == 48
        }
    }
}
