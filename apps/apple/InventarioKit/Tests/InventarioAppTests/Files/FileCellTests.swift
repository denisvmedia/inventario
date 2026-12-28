import Testing

@testable import InventarioApp
@testable import InventarioCore

struct FileCellTests {
    /// A list has new closures for all its cells after each tap, and it draws only the cells that are not equal.
    @Test
    func aCellIsDrawnAgainOnlyForWhatItShows() throws {
        let (file, sight) = (try InventarioCore.Attachment.sample("1", links: [("area", "kitchen")]), ListSight())
        func cell(isBusy: Bool = false, isSelected: Bool? = nil, canWrite: Bool = true) -> FileCell {
            FileCell(
                file: file, kind: .tiles, card: CardSize(FrameLayout(), scale: 1),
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
