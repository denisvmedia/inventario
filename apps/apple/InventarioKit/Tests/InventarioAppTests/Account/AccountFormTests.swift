import Foundation
import InventarioCore
import Testing

@testable import InventarioApp

struct AccountFormTests {
    private let calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/Prague") ?? .gmt
        return calendar
    }()

    // MARK: - Token

    private func form(needsPassword: Bool = true, needsCode: Bool = false) -> TokenForm {
        var form = TokenForm(needsPassword: needsPassword, needsCode: needsCode)
        form.name = "Scanner"
        return form
    }

    @Test
    func aTokenEndsAfterNinetyDaysUnlessThePersonChoosesAnother() throws {
        let today = try #require(calendar.date(from: DateComponents(year: 2026, month: 12, day: 25)))
        let form = TokenForm(needsPassword: true, needsCode: false, today: today, calendar: calendar)

        #expect(form.hasEnd)
        #expect(calendar.dateComponents([.year, .month, .day], from: form.lastDay)
            == DateComponents(year: 2027, month: 3, day: 25))
    }

    /// The server asks for the password only from an account that has one, and for the code only with a second step.
    @Test(arguments: [(true, true), (true, false), (false, true), (false, false)])
    func theFormAsksOnlyForWhatTheServerNeeds(needsPassword: Bool, needsCode: Bool) {
        var form = form(needsPassword: needsPassword, needsCode: needsCode)
        #expect((form.token == nil) == (needsPassword || needsCode))

        form.password = "Password1"
        #expect((form.token == nil) == needsCode)
        form.code = "123 456"

        #expect(form.token == NewAccessToken(
            name: "Scanner", scope: .readOnly, inventory: nil, lastDay: form.lastDay,
            password: needsPassword ? Secret("Password1") : nil, code: needsCode ? Secret("123456") : nil
        ))
    }

    @Test
    func aTokenForTheInboxNeedsAnInventory() {
        var form = form(needsPassword: false)
        form.scope = .intake
        #expect(form.token == nil)

        form.inventory = "home"
        #expect(form.token != nil)
    }

    @Test
    func aTokenCanStayForever() {
        var form = form(needsPassword: false)
        form.hasEnd = false

        #expect(form.token == NewAccessToken(
            name: "Scanner", scope: .readOnly, inventory: nil, lastDay: nil, password: nil, code: nil
        ))
    }

    @Test
    func aBlankOrLongNameOfATokenIsNotSent() {
        var form = form(needsPassword: false)
        form.name = "  "
        #expect(form.token == nil)

        form.name = String(repeating: "a", count: 120)
        #expect(form.name.count == 100)
    }

    // MARK: - Password

    @Test
    func aNewPasswordNeedsTheOldOneIfThereIsOne() {
        var form = PasswordForm(hasOld: true)
        form.new = "Password2"
        #expect(!form.isComplete)
        form.old = "Password1"
        #expect(form.isComplete)

        var first = PasswordForm(hasOld: false)
        first.new = "Password2"
        #expect(first.isComplete)
        first.new = "short"
        #expect(!first.isComplete)
        #expect(first.problem == .passwordShort)
    }

    @Test(arguments: [
        (Failure.wrongPassword, PasswordForm.Field.old), (.passwordCommon, .new), (.passwordPersonal, .new),
        (.passwordPattern, .new), (.passwordShort, .new), (.network, nil), (nil, nil)
    ])
    func aRefusalIsAtItsField(failure: Failure?, field: PasswordForm.Field?) {
        #expect(PasswordForm.field(of: failure) == field)
    }

    // MARK: - Profile

    @Test
    func onlyWhatHasChangedIsSent() {
        var form = ProfileForm(.sample(name: "Person", inventory: "home"))
        #expect(form.change == ProfileChange())
        #expect(!form.canSave)

        form.name = "Another"
        #expect(form.change == ProfileChange(name: "Another"))
        form.name = "Person"
        form.defaultInventory = "office"
        #expect(form.change == ProfileChange(defaultInventory: "office"))
        #expect(form.canSave)

        form.name = " "
        #expect(!form.canSave)
    }

    /// The server refuses to take the choice back.
    @Test
    func theLastOneOpenedIsAChoiceOnlyWithoutAnother() {
        #expect(ProfileForm(.sample()).canChooseLast)
        #expect(!ProfileForm(.sample(inventory: "home")).canChooseLast)
    }
}
