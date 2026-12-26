import Foundation
import Testing

@testable import InventarioCore

/// A new item is created once, whatever happens on the way.
@Suite(.timeLimit(.minutes(5)))
struct NewItemTests {
    @Test
    func anItemIsADraftFirst() async throws {
        let bench = try await FormBench()
        let user = try await FormUser.new(at: bench)
        user.type {
            $0.brand = " Acme "
            $0.price = "1 200,50"
            $0.moreSerials = "A-1\n A-2 \n\nA-1"
        }
        try user.add("picture")

        let id = try await user.save()

        #expect(bench.requests() == ["POST drafts", "POST promote", "POST file", "POST links"])
        #expect(bench.world.items == [id])
        let item = try bench.item(id)
        #expect(item["name"] == "Drill")
        #expect(item["brand"] == "Acme")
        #expect(item["type"] == "other")
        #expect(item["status"] == "in_use")
        #expect(item["original_price"] == "1200.50")
        #expect(item["original_price_currency"] == "EUR")
        #expect(item["extra_serial_numbers"] == ["A-1", "A-2"])
        #expect(bench.world.files.map(\.links) == [["commodity \(id)": "images"]])
        #expect(user.form.files.isEmpty)
        #expect(!user.form.isEdited)
    }

    /// The app can end after each of the notes that the form makes, also right after a request.
    @Test(arguments: 1...9)
    func theAppCanEndAtEachStep(step: Int) async throws {
        let bench = try await FormBench()
        let user = try await FormUser.new(at: bench)
        try user.add("picture")
        try user.add("paper", name: "Receipt.pdf", type: "application/pdf")
        user.ends(at: step)
        _ = try? await user.save()

        let id = try await user.restarted().save()

        #expect(bench.world.items == [id])
        #expect(bench.world.drafts.isEmpty)
        #expect(bench.world.files.count == 2)
        #expect(bench.world.files.allSatisfy { $0.links.keys.sorted() == ["commodity \(id)"] })
    }

    /// Each answer gets lost once, and the person tries again.
    @Test(arguments: ["POST drafts", "POST promote", "POST file", "POST links"])
    func eachAnswerCanGetLost(request: String) async throws {
        let bench = try await FormBench()
        let user = try await FormUser.new(at: bench)
        try user.add("picture")
        bench.world.next(request, .lostAnswer)
        await #expect(throws: Failure.network) { try await user.save() }

        let id = try await user.restarted().save()

        #expect(bench.world.items == [id])
        #expect(bench.world.drafts.isEmpty)
        #expect(bench.world.files.map(\.links) == [["commodity \(id)": "images"]])
    }

    @Test
    func aLostPromotionIsRepeatedWithTheSameKey() async throws {
        let bench = try await FormBench()
        let user = try await FormUser.new(at: bench)
        bench.world.next("POST promote", .lostAnswer)

        await #expect(throws: Failure.network) { try await user.save() }
        #expect(user.form.isPromoting)
        #expect(!user.form.isUnsaved)
        // The limit of requests says nothing about the first try.
        bench.world.next("POST promote", .refusal(429))
        await #expect(throws: Failure.rateLimited) { try await user.save() }
        #expect(user.form.isPromoting)
        try await user.save()

        #expect(bench.requests() == ["POST drafts", "POST promote", "POST promote", "POST promote"])
        let sent = Set(bench.server.requests.dropFirst().map(\.text))
        #expect(sent.count == 1)
        #expect(bench.world.items.count == 1)
        #expect(!user.form.isPromoting)
    }

    @Test(arguments: [(400, Failure.invalidFields), (403, .forbidden), (429, .rateLimited), (413, .tooLarge)])
    func aRefusalLetsThePersonChangeTheForm(status: Int, failure: Failure) async throws {
        let bench = try await FormBench()
        let user = try await FormUser.new(at: bench)
        bench.world.next("POST promote", .refusal(status))

        await #expect(throws: failure) { try await user.save() }

        #expect(!user.form.isPromoting)
        let again = try user.restarted()
        #expect(!again.form.isPromoting)
        again.type { $0.name = "Hammer" }
        let id = try await again.save()
        #expect(try bench.item(id)["name"] == "Hammer")
        #expect(bench.world.items == [id])
    }

    @Test(arguments: [500, 502, 401])
    func anythingElseKeepsTheFormAsItWasSent(status: Int) async throws {
        let bench = try await FormBench()
        let user = try await FormUser.new(at: bench)
        bench.world.next("POST promote", .refusal(status))
        bench.world.next("POST promote", .refusal(status))

        await #expect(throws: Failure.self) { try await user.save() }

        #expect(user.form.isPromoting)
    }

    /// Without the note on the disk, the app would not know after its end that the item can be there.
    @Test
    func aFullDiskStopsThePromotion() async throws {
        let bench = try await FormBench()
        let user = try await FormUser.new(at: bench)
        // The folder of the account is not a folder any more.
        try? FileManager.default.removeItem(at: bench.folder.file("lasting/accounts"))
        try Data().write(to: bench.folder.file("lasting/accounts"))

        await #expect(throws: Failure.storage) { try await user.save() }

        #expect(bench.requests() == [])
        #expect(!user.form.isPromoting)
        #expect(user.form.values.name == "Drill")
    }

    @Test
    func onlyTheFileThatIsMissingGoesAgain() async throws {
        let bench = try await FormBench()
        let user = try await FormUser.new(at: bench)
        try user.add("first", name: "First.jpg")
        try user.add("second", name: "Second.jpg")
        try user.add("third", name: "Third.jpg")
        bench.world.next("POST file", .refusal(422))

        await #expect(throws: FormRefusal.file(.invalidFields)) { try await user.save() }
        #expect(user.form.files.map(\.title) == ["First.jpg"])
        #expect(user.form.waitsForFiles)
        #expect(user.form.isEdited)
        let count = bench.server.requests.count
        let id = try await user.restarted().save()

        #expect(bench.requests(from: count) == ["GET files", "POST file", "POST links"])
        #expect(bench.world.files.map(\.name) == ["First.jpg", "Third.jpg", "Second.jpg"])
        #expect(bench.world.files.allSatisfy { $0.links == ["commodity \(id)": "images"] })
        #expect(bench.world.items == [id])
    }

    @Test
    func aFileWithoutItsCopyIsAFailure() async throws {
        let bench = try await FormBench()
        let user = try await FormUser.new(at: bench)
        try user.add("picture")
        try FileManager.default.removeItem(at: user.copy.file(user.form.files[0].id))

        await #expect(throws: FormRefusal.file(.storage)) { try await user.save() }

        #expect(user.form.waitsForFiles)
        #expect(bench.world.items.count == 1)
    }

    @Test
    func anEditAfterThatIsAChangeOfTheSavedItem() async throws {
        let bench = try await FormBench()
        let user = try await FormUser.new(at: bench)
        try user.add("picture")
        bench.world.next("POST file", .refusal(500))
        await #expect(throws: Failure.server) { try await user.save() }

        user.type { $0.name = "Hammer" }
        #expect(!user.form.waitsForFiles)
        let id = try await user.save()

        #expect(bench.world.items == [id])
        #expect(try bench.item(id)["name"] == "Hammer")
        #expect(bench.requests().filter { $0 == "POST promote" }.count == 1)
        #expect(bench.world.files.map(\.links) == [["commodity \(id)": "images"]])
    }

    @Test
    func aFileOfTheServerIsOnlyAttached() async throws {
        let bench = try await FormBench()
        let user = try await FormUser.new(at: bench)
        let manual = try Attachment(["id": "f9", "attributes": ["mime_type": "application/pdf", "title": "Manual"]])
        user.form.files = [FormFile(manual)]

        let id = try await user.save()

        #expect(bench.requests() == ["POST drafts", "POST promote", "POST links"])
        #expect(bench.world.files.map(\.links) == [["commodity \(id)": "documents"]])
    }
}
