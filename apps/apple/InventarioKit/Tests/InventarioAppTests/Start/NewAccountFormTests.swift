import InventarioCore
import Testing

@testable import InventarioApp

struct NewAccountFormTests {
    private nonisolated static let token = "abcdefghij0123456789"

    private func form() throws -> NewAccountForm {
        var form = NewAccountForm(endpoint: try Endpoint("home.example"))
        (form.name, form.email, form.password) = ("Person", "person@example.org", "Password1")
        return form
    }

    @Test
    func aCompleteFormMakesAnAccount() throws {
        #expect(try form().account != nil)
        #expect(try form().problems.isEmpty)
    }

    @Test
    func aFormKeepsItsContentToItself() throws {
        let form = try form()
        #expect("\(form)" == "NewAccountForm")
        #expect(Mirror(reflecting: form).children.isEmpty)
    }

    @Test
    func aMissingFieldIsNotAProblemButKeepsTheButtonOff() throws {
        for field in [\NewAccountForm.name, \.email, \.password] {
            var form = try form()
            form[keyPath: field] = ""
            #expect(form.account == nil)
            #expect(form.problems.isEmpty)
        }
    }

    @Test(arguments: [token, "https://home.example/invite/\(token)", " "])
    func anInvitationOfThisServerIsAccepted(text: String) throws {
        var form = try form()
        form.invitation = text
        #expect(form.problems.isEmpty)
        #expect(form.account != nil)
    }

    @Test(arguments: ["https://other.example/invite/\(token)", "short", "https://home.example/register"])
    func anyOtherTextIsAProblem(text: String) throws {
        var form = try form()
        form.invitation = text
        #expect(form.problems == [.invitation])
        #expect(form.account == nil)
    }

    @Test
    func anEmailNeedsAnAtSign() throws {
        var form = try form()
        form.email = "person"
        #expect(form.problems == [.email])
        #expect(form.account == nil)
    }

    @Test
    func longTextsAreCutButNotThePassword() throws {
        var form = try form()
        let long = String(repeating: "ä", count: 300)
        (form.name, form.email, form.password) = (long, long, long)
        #expect(form.name.count == 100)
        #expect(form.email.count == 254)
        #expect(form.password == long)
    }

    @Test
    func theEmailOfThePageBeforeIsNotAnEdit() throws {
        var form = NewAccountForm(endpoint: try Endpoint("home.example"), email: "person@example.org")
        #expect(!form.isEdited)
        form.name = "P"
        #expect(form.isEdited)
    }

    @Test
    func anotherEmailIsAnEdit() throws {
        var form = NewAccountForm(endpoint: try Endpoint("home.example"), email: "person@example.org")
        form.email = "other@example.org"
        #expect(form.isEdited)
        form.email = "person@example.org"
        #expect(!form.isEdited)
    }
}
