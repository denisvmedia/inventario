import Testing

@testable import InventarioApp
@testable import InventarioCore

struct FileCellTests {
    @Test
    func spokenActionsFollowTheMenuAndLeaveSwipeActionsToTheList() throws {
        let file = try InventarioCore.Attachment.sample("1", links: [("area", "kitchen")])
        func actions(
            _ kind: ListForm.Kind, canWrite: Bool = true, busy: Bool = false, selection: Bool? = nil
        ) -> [FileAction] {
            FileCell(
                file: file, owners: file.owners, kind: kind, card: CardSize(scale: 1),
                groups: file.actions(others: file.owners, canWrite: canWrite), isBusy: busy, isSelected: selection,
                sight: ListSight(), open: {}, act: { _ in }, nearEnd: {}
            ).spokenActions
        }
        let menu = file.actions(others: file.owners, canWrite: true).flatMap { $0 }
        #expect(menu.contains(.trash))
        #expect(actions(.tiles) == menu)
        #expect(actions(.cards) == menu)
        #expect(actions(.rows) == menu.filter { $0 != .trash })
        #expect(actions(.tiles, canWrite: false) == file.owners.map(FileAction.open))
        #expect(actions(.tiles, busy: true).isEmpty)
        #expect(actions(.tiles, selection: false).isEmpty)
        #expect(actions(.tiles, selection: true).isEmpty)
    }

    /// A list has new closures for all its cells after each tap, and it draws only the cells that are not equal.
    @Test
    func aCellIsDrawnAgainOnlyForWhatItShows() throws {
        let (file, sight) = (try InventarioCore.Attachment.sample("1", links: [("area", "kitchen")]), ListSight())
        func cell(isBusy: Bool = false, isSelected: Bool? = nil, canWrite: Bool = true) -> FileCell {
            FileCell(
                file: file, owners: file.owners, kind: .tiles, card: CardSize(scale: 1),
                groups: file.actions(others: file.owners, canWrite: canWrite), isBusy: isBusy, isSelected: isSelected,
                sight: sight, open: {}, act: { _ in }, nearEnd: {}
            )
        }
        #expect(cell() == cell())
        #expect(cell(isSelected: true) == cell(isSelected: true))
        #expect(cell() != cell(isSelected: false))
        #expect(cell(isSelected: true) != cell(isSelected: false))
        #expect(cell() != cell(isBusy: true))
        #expect(cell() != cell(canWrite: false))
    }
}
