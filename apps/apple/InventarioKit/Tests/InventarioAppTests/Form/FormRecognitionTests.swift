import Foundation
import Testing

@testable import InventarioApp
@testable import InventarioCore

/// What the server finds on the photos, next to a person who fills in the form.
@Suite(.timeLimit(.minutes(5)))
struct FormRecognitionTests {
    private let subject = ItemForm.Subject.new(UUID())
    private nonisolated static let drill = ScannedProduct(
        values: ["name": "Drill", "type": "tools", "original_price": 5]
    )
    private nonisolated static let lamp = ScannedProduct(values: ["name": "Lamp", "brand": "Glow"])

    private func device(finds products: ScannedProduct...) async throws -> FormDevice {
        let device = try await FormDevice()
        device.service.change { $0.products = { _ in products } }
        return device
    }

    /// Opens the form with a photo, as the camera does.
    private func open(on device: FormDevice, _ files: [PickedFile] = [.sample()]) -> FormModel {
        device.open(subject, start: NewItem(files: Handover(files)))
    }

    private func state(of model: FormModel) -> RecognizedPhotos.State? { model.form?.recognized?.state }

    @Test
    func aPhotoFillsInTheForm() async throws {
        let device = try await device(finds: Self.drill)
        let model = open(on: device)
        #expect(model.expectsRecognition)
        model.askForTheName()
        #expect(model.wish == nil, "The keyboard would keep the name out of its field")
        try await wait { state(of: model) == .done }

        #expect(model.form?.values.name == "Drill")
        #expect(model.form?.values.type == "tools")
        #expect(model.isSuggested(.name) && !model.isSuggested(.brand))
        #expect(model.view.isPurchaseOpen, "The price has to be checked")
        #expect(model.view.sheet == nil)
        #expect(device.service.now.recognized.map(\.files.count) == [1])
        model.change { $0.name = "Drill 2" }
        #expect(!model.isSuggested(.name))
    }

    @Test
    func thePersonIsFasterThanTheServer() async throws {
        let device = try await device()
        let answer = Hold()
        device.service.change { $0.products = { [wait = answer.wait] _ in
            await wait()
            return [Self.drill]
        } }
        let model = open(on: device)
        try await wait { state(of: model) == .running }
        #expect(model.isEditable)
        model.change { $0.name = "My drill" }
        model.choose(type: "other")

        answer.end()
        try await wait { state(of: model) == .done }

        #expect(model.form?.values.name == "My drill")
        #expect(model.form?.values.type == "other")
        #expect(model.form?.values.price == "5")
    }

    /// More photos of the same thing do not ask the server again.
    @Test
    func theServerIsAskedOnce() async throws {
        let device = try await device(finds: Self.lamp)
        let model = open(on: device)
        try await wait { state(of: model) == .done }
        model.change { $0.name = "" }
        model.add([.sample()])
        try await wait { model.copying.isEmpty && model.form?.files.count == 2 }

        #expect(device.service.now.recognized.count == 1)
        #expect(device.open(subject).form?.recognized == model.form?.recognized)
        #expect(device.service.now.recognized.count == 1)
    }

    @Test
    func aNamedItemAndAnOldOneAreNotRecognized() async throws {
        let device = try await device(finds: Self.lamp)
        let model = device.open(subject)
        model.change { $0.name = "Bicycle" }
        model.add([.sample()])
        try await wait { model.copying.isEmpty }
        #expect(state(of: model) == nil)

        let old = try FormDevice.item(["name": "", "type": "tools"])
        device.service.change { $0.form = .success(old) }
        let item = device.open(.item("1"))
        await item.load()
        item.add([.sample()])
        try await wait { item.copying.isEmpty }
        #expect(device.service.now.recognized.isEmpty)
    }

    /// The first file cannot be read by a model, and the second one can.
    @Test
    func theFirstUsableFileCounts() async throws {
        let device = try await device(finds: Self.lamp)
        let model = open(on: device, [PickedFile(isPhoto: false) { file in
            try Data("text".utf8).write(to: file)
            return .init(name: "Notes.txt", mimeType: "text/plain")
        }])
        try await wait { model.form?.files.count == 1 && model.copying.isEmpty }
        try await wait { model.wish == .name }
        #expect(state(of: model) == nil)

        model.add([.sample()])
        try await wait { state(of: model) == .done }
    }

    // MARK: - Several products

    @Test
    func thePersonChoosesAmongSeveralProducts() async throws {
        let device = try await device(finds: Self.drill, Self.lamp)
        let model = open(on: device)
        try await wait { state(of: model) == .done }
        #expect(model.view.sheet == .products)
        #expect(model.form?.values.name == "Drill")
        model.change { $0.price = "7" }

        model.choose(product: 1)

        #expect(model.form?.values.name == "Lamp")
        #expect(model.form?.values.type == "other")
        #expect(model.form?.values.price == "7")
        // After a restart, the list is still there.
        #expect(device.open(subject).products.map(\.name) == ["Drill", "Lamp"])
    }

    @Test
    func theListDoesNotInterruptThePerson() async throws {
        let device = try await device(finds: Self.drill, Self.lamp)
        let model = open(on: device)
        model.focus = .name
        try await wait { state(of: model) == .done }

        #expect(model.view.sheet == nil)
        #expect(model.form?.values.name == "")
        model.leave(.name)
        #expect(model.form?.values.name == "Drill")
    }

    @Test
    func allProductsGoToTheServer() async throws {
        let device = try await device(finds: Self.drill, Self.lamp)
        device.service.change { $0.review = .failure(.scanUnavailable) }
        let model = open(on: device)
        try await wait { state(of: model) == .done }
        #expect(model.canReviewAll)
        model.reviewAll()
        #expect(model.view.sheet == nil)
        try await wait { !model.isBusy }
        #expect(model.submission.failure == .scanUnavailable)
        #expect(model.end == nil && model.form?.files.count == 1)

        device.service.change { $0.review = .success("review") }
        model.reviewAll()
        try await wait { model.end != nil }

        #expect(model.end == .review)
        #expect(device.store.reopened(in: "home") == nil)
    }

    /// The server makes no drafts from a WebP picture, and it would be lost.
    @Test
    func allProductsNeedFilesThatTheServerReads() async throws {
        let device = try await device(finds: Self.drill, Self.lamp)
        let model = open(on: device, [.sample(), PickedFile(isPhoto: true) { file in
            try Data("picture".utf8).write(to: file)
            return .init(name: "Lamp.webp", mimeType: "image/webp")
        }])
        try await wait { state(of: model) == .done }

        #expect(!model.canReviewAll)
    }

    // MARK: - Without a result

    @Test(arguments: [
        (nil, "Nothing was recognized on the photo. Fill in the form by hand."),
        (.scanUnavailable, "Photo recognition is not set up on this server."),
        (.scanFailed, "The photo could not be recognized."), (.rateLimited, "Too many attempts.")
    ] as [(Failure?, String)])
    func theFormSaysWhyItIsEmpty(failure: Failure?, text: String) async throws {
        let ends: [Failure?: RecognizedPhotos.State] = [nil: .nothing, .scanUnavailable: .unavailable]
        let end = ends[failure] ?? .failed
        let device = try await device()
        device.service.change { $0.products = { _ in
            if let failure { throw failure }
            return []
        } }
        let model = open(on: device)
        try await wait { state(of: model) == end }

        #expect(model.recognitionText.map { String(localized: $0) }?.hasPrefix(text) == true)
        #expect(model.wish == .name)
        #expect(model.form?.files.count == 1)
    }

    @Test
    func anotherTryCanWork() async throws {
        let device = try await device()
        device.service.change { $0.products = { _ in throw Failure.network } }
        let model = open(on: device)
        try await wait { state(of: model) == .failed }
        device.service.change { $0.products = { _ in [Self.lamp] } }

        // The system had ended the request while the app was away.
        model.returned()
        try await wait { state(of: model) == .done }

        #expect(model.form?.values.name == "Lamp")
        #expect(model.recognitionFailure == nil)
        model.returned()
        #expect(state(of: model) == .done)
    }

    // MARK: - Its end

    @Test
    func aSaveDoesNotWaitForTheServer() async throws {
        let device = try await device()
        let answer = Hold()
        device.service.change {
            $0.products = { [wait = answer.wait] _ in
                await wait()
                return [Self.drill]
            }
            $0.save = { _, _ in throw Failure.network }
        }
        let model = open(on: device)
        try await wait { state(of: model) == .running }
        model.change { $0.name = "Box" }
        _ = model.save()
        try await wait { !model.isBusy }
        answer.end()
        try await Task.sleep(for: .milliseconds(50))

        #expect(state(of: model) == nil)
        #expect(model.form?.values.type == "other")
        #expect(device.service.now.saved.map(\.values.price) == [""])
    }

    @Test
    func withoutItsPhotoThereIsNothingToRecognize() async throws {
        let device = try await device()
        let answer = Hold()
        device.service.change { $0.products = { [wait = answer.wait] _ in
            await wait()
            return [Self.drill]
        } }
        let model = open(on: device)
        try await wait { state(of: model) == .running }
        model.remove(try #require(model.form?.files.first))
        answer.end()
        try await Task.sleep(for: .milliseconds(50))

        #expect(state(of: model) == nil)
        #expect(model.form?.values.name == "")
    }

    @Test
    func theServerIsAskedAgainWhenTheAppHasEndedBeforeTheAnswer() async throws {
        let device = try await device()
        device.service.change { $0.products = { _ in throw CancellationError() } }
        let first = open(on: device)
        try await wait { device.service.now.recognized.count == 1 }
        #expect(state(of: first) == .running)
        device.service.change { $0.products = { _ in [Self.lamp] } }

        let second = device.open(subject)
        try await wait { state(of: second) == .done }

        #expect(second.form?.values.name == "Lamp")
    }

    /// The types come after the answer.
    @Test
    func aLateListOfTypesStillGetsTheSuggestion() async throws {
        let device = try await FormDevice(types: [])
        device.service.change {
            $0.types = .success(ItemType.samples)
            $0.products = { _ in [Self.drill] }
        }
        let model = open(on: device)
        try await wait { state(of: model) == .done }
        #expect(model.form?.values.type == "")

        await model.loadTypes()

        #expect(model.form?.values.type == "tools")
        #expect(model.isSuggested(.type))
    }
}
