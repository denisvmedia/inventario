import Testing

@testable import InventarioApp

/// The fields are numbers. The wish is about the first one.
struct FocusCourseTests {
    /// The steps up to the end, for the fields that have the keyboard one after the other.
    private func steps(from old: Int? = nil, _ holders: [Int?]) -> [FocusCourse<Int>.Step] {
        var course = FocusCourse(to: 1, from: old)
        var steps: [FocusCourse<Int>.Step] = []
        for holder in holders where steps.last != .end { steps.append(course.next(holder: holder)) }
        return steps
    }

    @Test
    func theFieldHasToKeepTheKeyboard() {
        #expect(steps([nil, 1, nil, 1, 1]) == [.take, .wait, .take, .wait, .end])
    }

    @Test(arguments: 0..<10)
    func aFieldThatThePersonChoosesKeepsTheKeyboard(earlier: Int) {
        #expect(steps(Array(repeating: nil, count: earlier) + [2]).last == .end)
        #expect(steps([1, 2]) == [.wait, .end])
    }

    /// SwiftUI moves the focus inside of a page, and needs a while for it.
    @Test
    func theFieldBeforeKeepsTheKeyboardUntilTheFocusMoves() {
        #expect(steps(from: 2, [2, 2, 2, 1, 1]) == [.wait, .wait, .wait, .wait, .end])
    }

    /// The list had to scroll to the field first, and SwiftUI has dropped the focus.
    @Test
    func theFieldBeforeGivesTheKeyboardAwayAfterHalfASecond() {
        #expect(steps(from: 2, [2, 2, 2, 2, 2, 2, 1, 1]) == [.wait, .wait, .wait, .wait, .wait, .take, .wait, .end])
    }

    @Test
    func thePersonCanGoBackToTheFieldBefore() {
        #expect(steps(from: 2, [2, 1, 2]) == [.wait, .wait, .end])
        #expect(steps(from: 2, [2, nil, 2]) == [.wait, .take, .end])
    }

    @Test(arguments: [nil, 2])
    func itEndsAfterFiveSeconds(holder: Int?) {
        let steps = steps(from: 2, Array(repeating: holder, count: 100))
        #expect(steps.count == 50)
        #expect(steps.last == .end)
    }
}
