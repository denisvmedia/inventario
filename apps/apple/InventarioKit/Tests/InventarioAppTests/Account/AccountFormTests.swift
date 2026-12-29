import Foundation
import InventarioCore
import Testing

@testable import InventarioApp

struct AccountFormTests {
    private let server = StubAccount()
    private let calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/Prague") ?? .gmt
        return calendar
    }()

    // MARK: - Token

    private func form(needsPassword: Bool = true, needsCode: Bool = false) -> TokenForm {
        var form = TokenForm(TokenNeeds(password: needsPassword, code: needsCode))
        form.name = "Scanner"
        return form
    }

    @Test
    func aTokenEndsAfterNinetyDaysUnlessThePersonChoosesAnother() throws {
        let today = try #require(calendar.date(from: DateComponents(year: 2026, month: 12, day: 25)))
        let form = TokenForm(TokenNeeds(password: true, code: false), today: today, calendar: calendar)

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
    func aTokenAcceptsAWholeBackupCode() {
        var form = form(needsPassword: false, needsCode: true)
        form.code = "12345"
        #expect(form.token == nil)
        form.code = "abcd-1234"
        #expect(form.token == NewAccessToken(
            name: "Scanner", scope: .readOnly, inventory: nil, lastDay: form.lastDay,
            password: nil, code: Secret("abcd-1234")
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

    @Test(arguments: [
        (Failure.wrongPassword, TokenForm.Field.password), (.wrongCode, .code), (.tokenLimit, nil), (nil, nil)
    ])
    func aRefusalOfATokenIsAtItsField(failure: Failure?, field: TokenForm.Field?) {
        #expect(form(needsPassword: true, needsCode: true).field(of: failure) == field)
        #expect(form(needsPassword: false, needsCode: false).field(of: failure) == nil)
    }

    private func send(_ form: TokenForm) async throws -> TokenForm.Answer {
        var form = form
        (form.password, form.code) = ("Password1", "123456")
        return try await form.send(try #require(form.token), to: server)
    }

    /// The person has turned the second step on, or has set a password, on another device.
    @Test
    func aFormThatLacksAFieldGetsIt() async throws {
        #expect(try await send(form()) == .created(TokenSecret(text: "inv_secret")))

        server.change { ($0.refusals, $0.status) = (["token": .wrongCode], .active(backupCodes: 9)) }
        #expect(try await send(form()) == .needsMore(TokenNeeds(password: true, code: true)))
        await #expect(throws: Failure.wrongCode) { try await send(form(needsCode: true)) }

        server.change { ($0.refusals, $0.status) = (["token": .wrongPassword], .off) }
        #expect(try await send(form(needsPassword: false)) == .needsMore(TokenNeeds(password: true, code: false)))
        await #expect(throws: Failure.wrongPassword) { try await send(form()) }
    }

    /// The person reads the refusal then, because there is nothing to add.
    @Test
    func aRefusalWithoutAReasonIsShown() async {
        server.change { $0.refusals = ["token": .wrongCode] }
        await #expect(throws: Failure.wrongCode) { try await send(form()) }

        server.change { $0.refusals = ["token": .wrongCode, "status": .network] }
        await #expect(throws: Failure.wrongCode) { try await send(form()) }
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
        #expect(PasswordForm(hasOld: true).field(of: failure) == field)
        #expect(PasswordForm(hasOld: false).field(of: failure) == (field == .old ? nil : field))
    }

    /// The account has got its first password on another device.
    @Test
    func aFormWithoutTheOldPasswordGetsItsField() async throws {
        server.change { $0.refusals = ["password": .wrongPassword] }
        #expect(try await PasswordForm(hasOld: false).send(to: server) == .needsOld)
        await #expect(throws: Failure.wrongPassword) { try await PasswordForm(hasOld: true).send(to: server) }

        server.change { $0.profile = .sample(hasPassword: false) }
        await #expect(throws: Failure.wrongPassword) { try await PasswordForm(hasOld: false).send(to: server) }

        server.change { $0.refusals = [:] }
        #expect(try await PasswordForm(hasOld: false).send(to: server) == .changed)
    }

    // MARK: - Device

    @Test(arguments: [("Safari, iPhone", "Safari, iPhone"), ("", "Unknown device")])
    func aDeviceHasATitle(name: String, title: String) {
        // The samples have a type with this name, too.
        let device = InventarioCore.Device(id: "1", name: name, isThisOne: false, signedIn: nil, address: "")
        #expect(device.title == title)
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
