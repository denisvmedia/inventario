import InventarioCore
import Testing

@testable import InventarioApp

struct InboxNavigationTests {
    private let navigator = Navigator(nil, in: "home")

    /// The first page of a tab.
    private func page(in tab: AppTab) throws -> Navigator.Page {
        .step(tab, try #require(navigator.steps(of: tab).first))
    }

    /// The page goes away, and the other tab opens at its root.
    @Test
    func aPageCanLeadToTheRootOfAnotherTab() throws {
        navigator.open(.item(id: "1"), after: .root(.files))
        navigator.choose(.inbox)
        navigator.open(.batch(id: "1"), after: .root(.inbox))
        let review = try page(in: .inbox)

        navigator.close(review, for: .files)

        #expect(navigator.tab == .files)
        #expect(navigator.path(of: .files).isEmpty)
        #expect(navigator.path(of: .inbox).isEmpty)

        // The request of a page that is gone changes nothing.
        navigator.choose(.items)
        navigator.close(review, for: .files)
        #expect(navigator.tab == .items)
    }

    /// A scan can start with the camera, or on files that are there already.
    @Test
    func aReviewOpensInTheInbox() throws {
        navigator.open(.item(id: "1"), after: .root(.items))
        navigator.open(.scan(area: nil), after: try page(in: .items))
        let camera = Navigator.Page.modal(try #require(navigator.modal).id)

        navigator.open(.batch(id: "2"), after: camera)

        #expect(navigator.modal == nil)
        #expect(navigator.tab == .inbox)
        #expect(navigator.path(of: .inbox) == [.batch(id: "2")])
        #expect(navigator.path(of: .items) == [.item(id: "1")])

        // Within the tab it is a page like any other.
        navigator.close(try page(in: .inbox))
        navigator.open(.batch(id: "3"), after: .root(.inbox))
        #expect(navigator.path(of: .inbox) == [.batch(id: "3")])
    }
}
