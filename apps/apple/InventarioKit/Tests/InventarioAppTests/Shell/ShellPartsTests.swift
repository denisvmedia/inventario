import SwiftUI
import Testing
import UIKit

@testable import InventarioApp
@testable import InventarioCore

struct InvitationSearchTests {
    private let service = StubInventories()
    private let token = "made-up-invitation-0123456789"

    private func search(clock: any Clock<Duration> = HastyClock()) throws -> InvitationSearch {
        InvitationSearch(service, endpoint: try Endpoint("home.example"), clock: clock)
    }

    private func answer(isUsed: Bool = false, isExpired: Bool = false) {
        service.change {
            $0.invitation = .success(Invitation(name: "Office", icon: "", isUsed: isUsed, isExpired: isExpired))
        }
    }

    @Test
    func anInvitationTellsWhereItLeads() async throws {
        answer()
        let search = try search()

        await search.look(at: "https://home.example/invite/\(token)")

        #expect(search.result == .found(token: token, name: "Office"))
        #expect(search.token == token)
    }

    @Test(arguments: [(true, false), (false, true)])
    func aSpentInvitationCannotBeAccepted(isUsed: Bool, isExpired: Bool) async throws {
        answer(isUsed: isUsed, isExpired: isExpired)
        let search = try search()

        await search.look(at: token)

        #expect(search.result == .spent)
        #expect(search.token == nil)
    }

    @Test
    func aLinkOfAnotherServerIsNoInvitation() async throws {
        answer()
        let search = try search()

        await search.look(at: "https://other.example/invite/\(token)")

        #expect(search.result == .wrongLink)
    }

    @Test
    func anInvitationThatTheServerDoesNotKnowIsAWrongLink() async throws {
        let search = try search()
        await search.look(at: token)
        #expect(search.result == .wrongLink)

        service.change { $0.invitation = .failure(.network) }
        await search.look(at: token)
        #expect(search.result == .failed(.network))

        await search.look(at: "")
        #expect(search.result == .none)
    }

    @Test
    func aTextThatIsBeingTypedIsNotWrong() async throws {
        let (naps, slept) = AsyncStream.makeStream(of: Duration.self)
        let clock = NappingClock(wakesAfter: InvitationSearch.pause) { slept.yield($0) }
        let search = try search(clock: clock)

        let look = Task {
            await search.look(at: "https://ho")
            slept.finish()
        }
        for await nap in naps where nap > InvitationSearch.pause { break }

        #expect(search.result == .none)
        look.cancel()
        await look.value
        #expect(search.result == .none)
    }
}

struct ShellPartsTests {
    @Test
    func aBadgeHasTwoDigits() {
        #expect(InventoryFrame.badge(0) == nil)
        #expect(InventoryFrame.badge(7) == Text(verbatim: "7"))
        #expect(InventoryFrame.badge(99) == Text(verbatim: "99"))
        #expect(InventoryFrame.badge(120) == Text(verbatim: "99+"))
    }

    @Test
    func aNewInventoryKeepsTheLimitsOfTheServer() {
        var form = NewInventoryForm(currency: "EUR")
        #expect(form.inventory == nil)

        form.name = String(repeating: "a", count: 120)
        form.currency = "czkk"

        #expect(form.name.count == 100)
        #expect(form.currency == "CZK")
        #expect(form.inventory != nil)
    }

    @Test
    func theNetworkReturnsOnlyAfterItWasGone() {
        let status = LastStatus()

        #expect([true, false, false, true, true].map(status.isReturn) == [false, false, false, true, false])
    }

    /// Where the bar with the tabs takes a touch: at its leading edge, in the middle and at the place of the button.
    @Test(arguments: [
        ([true, false, false], true), ([true, true, true], false),
        // A bar that does not work now, for example under a question, and one with a gap in the middle.
        ([false, false, false], false), ([true, false, true], false), ([true, true, false], false)
    ])
    func onlyABarThatIsSmallForCertainMakesRoomForTheButton(touches: [Bool], isSmall: Bool) {
        let bar = TouchBar(frame: CGRect(x: 0, y: 0, width: 400, height: 83))
        bar.touches = touches

        #expect((TabBarWatch.shrunkCenter(of: bar) != nil) == isSmall)
        bar.isHidden = true
        #expect(TabBarWatch.shrunkCenter(of: bar) == nil)
    }

    /// The person must not think that the device has forgotten the session.
    @Test
    func aSignOutThatFailsSaysWhy() async {
        let exit = Exit { throw Failure.storage }

        await exit.leave()

        #expect(exit.failure == .storage)
        #expect(!exit.isLeaving)
    }

    /// The form of the window follows its width, and an iPhone on its side is wide but low.
    @Test
    func theLayoutFollowsTheWindow() {
        func layout(_ width: CGFloat, isLow: Bool = false, isLargeText: Bool = false) -> FrameLayout {
            FrameLayout(size: CGSize(width: width, height: 800), isLow: isLow, isLargeText: isLargeText)
        }
        #expect(!layout(402).isWide)
        #expect(!layout(874, isLow: true).isWide)
        #expect(layout(834).isWide)
    }

    /// The window counts, and not the device: an iPad mini, an iPad Air, the largest iPad, half of its screen and a
    /// screen on a cable.
    @Test(arguments: [
        (CGSize(width: 744, height: 1133), 3), (CGSize(width: 1133, height: 744), 4),
        (CGSize(width: 834, height: 1112), 3), (CGSize(width: 1112, height: 834), 4),
        (CGSize(width: 1032, height: 1376), 3), (CGSize(width: 1376, height: 1032), 4),
        (CGSize(width: 720, height: 600), 3), (CGSize(width: 1920, height: 1080), 5)
    ])
    func largeTilesAreThreeInAnUprightWindowAndFourInOneOnItsSide(size: CGSize, columns: Int) {
        #expect(FrameLayout(size: size).tileColumns == columns)
    }

    @Test
    func largeTextGetsFewerTiles() {
        #expect(FrameLayout(size: CGSize(width: 834, height: 1112), isLargeText: true).tileColumns == 2)
    }

    /// The titles of the tabs are longer in Russian than in English, and the field must not cover them.
    @Test
    func theSearchFieldStaysBetweenTheTabsAndTheButtons() {
        func layout(_ width: CGFloat, tabs: CGFloat, isLargeText: Bool = false) -> FrameLayout {
            FrameLayout(size: CGSize(width: width, height: 800), top: 80, tabsWidth: tabs, isLargeText: isLargeText)
        }
        #expect(layout(1210, tabs: 460).fieldWidth == 228)
        let russian = layout(1210, tabs: 570)
        #expect(russian.hasRoomOnTop)
        #expect(605 + 570 / 2 + russian.fieldWidth < 1210 - 104 - BarSize.margin)
        #expect(!layout(1210, tabs: 600, isLargeText: true).hasRoomOnTop)
        #expect(!layout(834, tabs: 460).hasRoomOnTop)
    }
}

/// A bar that takes a touch in some of three parts.
private final class TouchBar: UITabBar {
    var touches: [Bool] = []

    override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
        touches[Int(point.x * 3 / bounds.width)] ? self : nil
    }
}
