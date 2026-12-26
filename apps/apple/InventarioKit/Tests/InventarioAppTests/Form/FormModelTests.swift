import Foundation
@testable import InventarioCore
import Testing

@testable import InventarioApp

@Suite(.timeLimit(.minutes(1)))
struct FormModelTests {
    private let subject = ItemForm.Subject.new(UUID())

    // MARK: - Nothing typed is lost

    @Test
    func theFormIsThereAgainWithEverythingThatWasOpen() async throws {
        let device = try await FormDevice()
        let first = device.open(subject, start: NewItem(area: "a1"))
        #expect(!first.isRestored)
        #expect(!first.asksBeforeLeaving)
        first.change {
            $0.name = "Drill"
            $0.price = "1 200,"
        }
        first.view.isPurchaseOpen = true
        first.view.sheet = .seller
        first.view.seller = ["name": "Corner sh"]

        let second = device.open(subject)

        #expect(second.isRestored)
        #expect(second.form == first.form)
        #expect(second.form?.values.area == "a1")
        #expect(second.view == first.view)
        #expect(second.asksBeforeLeaving)
    }

    @Test
    func aDiscardedFormDoesNotComeBack() async throws {
        let device = try await FormDevice()
        let model = device.open(subject)
        model.change { $0.name = "Drill" }
        model.discard()
        // The last key of a field that goes away.
        model.change { $0.name = "Drills" }

        #expect(device.store.reopened(in: "home") == nil)
        #expect(!device.open(subject).isRestored)
    }

    @Test
    func aFailureLeavesEverythingInTheForm() async throws {
        let device = try await FormDevice()
        device.service.change { $0.save = { _, _ in throw Failure.network } }
        let model = device.open(subject)
        model.change { $0.name = "Drill" }

        #expect(model.save() == nil)
        try await wait { !model.isBusy }

        #expect(model.submission.failure == .network)
        #expect(model.isEditable)
        #expect(model.end == nil)
        #expect(device.open(subject).form?.values.name == "Drill")
    }

    // MARK: - Saving

    @Test
    func aSavedFormIsGoneFromTheDevice() async throws {
        let device = try await FormDevice()
        let model = device.open(subject)
        model.change { $0.name = "Drill" }

        #expect(model.save() == nil)
        try await wait { model.end != nil }

        #expect(model.end == .item("item-1"))
        #expect(device.store.reopened(in: "home") == nil)
    }

    @Test
    func aProblemOpensItsSectionAndNothingIsSent() async throws {
        let device = try await FormDevice()
        let model = device.open(subject)
        #expect(model.save() == .name)
        model.change {
            $0.name = "Drill"
            $0.webLinks = "shop"
            $0.price = "cheap"
        }

        #expect(model.save() == .price)
        #expect(model.view.isPurchaseOpen)
        #expect(!model.view.isMoreOpen)
        model.change { $0.price = "" }
        #expect(model.save() == .webLinks)
        #expect(model.view.isMoreOpen)
        #expect(device.service.now.saved.isEmpty)
    }

    /// A person can look at a form at each start and do nothing else. The network is gone, too.
    @Test(.timeLimit(.minutes(1)))
    func aFormThatStaysOnTheScreenComesBackEachTime() async throws {
        let device = try await FormDevice(types: [])
        device.service.change { $0.delay = .seconds(600) }
        device.open(subject).change { $0.name = "Drill" }
        for _ in 1...3 { #expect(device.store.reopened(in: "home") == subject) }

        let model = device.open(subject)
        #expect(model.copy.read()?.returns == 3)
        let page = Task { await model.run() }
        try await wait { model.copy.read()?.returns == 0 }
        page.cancel()

        #expect(device.store.reopened(in: "home") == subject)
    }

    /// Only the same request again tells whether the item is there.
    @Test
    func anInterruptedSaveLocksTheValues() async throws {
        let device = try await FormDevice()
        device.service.change {
            $0.save = { form, errand in
                var next = form
                next.isPromoting = true
                try await errand.keep(next)
                throw Failure.network
            }
        }
        let model = device.open(subject)
        model.change { $0.name = "Drill" }
        _ = model.save()
        try await wait { !model.isBusy }

        #expect(!model.isEditable)
        #expect(model.triesAgain)
        model.change { $0.name = "Hammer" }
        #expect(model.form?.values.name == "Drill")
        let again = device.open(subject)
        #expect(!again.isEditable)

        device.service.change { $0.save = { _, _ in "item-1" } }
        #expect(again.save() == nil)
        try await wait { again.end != nil }
        let names = device.service.now.saved.map(\.itemKey)
        #expect(Set(names).count == 1)
    }

    @Test
    func aChangeElsewhereIsNoFailure() async throws {
        let device = try await FormDevice()
        device.service.change { $0.save = { _, _ in throw FormRefusal.changed(both: [.notes]) } }
        let model = device.open(subject)
        model.change { $0.name = "Drill" }
        _ = model.save()
        try await wait { !model.isBusy }

        #expect(model.refusal == .changed(both: [.notes]))
        #expect(model.submission.failure == nil)
        #expect(model.end == nil)
    }

    /// The app has ended after the last file and before the page of the item.
    @Test
    func aFormWithNothingLeftToDoEnds() async throws {
        let device = try await FormDevice()
        let first = device.open(subject)
        first.change { $0.name = "Drill" }
        first.form?.areValuesSaved = true

        let second = device.open(subject)
        let run = Task { await second.run() }
        try await wait { second.end != nil }
        run.cancel()

        #expect(second.end == .item("item-1"))
    }

    @Test
    func aDraftNeedsNoName() async throws {
        let device = try await FormDevice()
        let model = device.open(subject)
        model.change { $0.price = "cheap" }

        model.saveDraft()
        try await wait { model.end != nil }

        #expect(model.end == .draft)
        #expect(device.service.now.drafts.first?.values.price == "cheap")
    }

    // MARK: - Lists

    @Test
    func anItemWithAnUnknownFieldWaitsForTheListOfFields() async throws {
        let inventories = StubInventories()
        let device = try await FormDevice(inventories)
        device.service.change {
            $0.form = Result { try FormDevice.item(["name": "Drill", "custom_fields": ["f1": "12"]]) }
                .mapError { _ in .unexpected }
        }
        let field = CustomField(
            id: "f1", name: "Length", kind: .number, options: [], templates: [], itemCount: 0, trashedItemCount: 0,
            draftCount: 0
        )
        inventories.change { $0.customFields = .success([field]) }
        let model = device.open(.item("1"))

        await model.load()

        let form = try #require(model.form)
        #expect(form.fields(in: model.context).map(\.name) == ["Length"])
        #expect(!model.lacksCustomFields)
    }

    @Test
    func theSectionsWithSomethingInThemAreOpen() async throws {
        let device = try await FormDevice()
        device.service.change {
            $0.form = Result { try FormDevice.item(["name": "Drill", "short_name": "Drill", "seller_id": "s1"]) }
                .mapError { _ in .unexpected }
        }
        let model = device.open(.item("1"))
        await model.load()

        #expect(model.view.isPurchaseOpen)
        #expect(!model.view.isMoreOpen)
    }

    @Test
    func aMissingListOfTypesCanBeLoadedAgain() async throws {
        let inventories = StubInventories()
        let device = try await FormDevice(inventories)
        let workspace = try await Workspace.sample(StubInventories())
        let model = FormModel(subject, in: workspace, service: device.service, store: device.store)
        await model.loadTypes()
        // An inventory always has types.
        #expect(model.typeFailure == .unexpected)
        device.service.change { $0.types = .failure(.network) }
        await model.loadTypes()
        #expect(model.typeFailure == .network)

        device.service.change { $0.types = .success(ItemType.samples) }
        await model.loadTypes()
        #expect(model.typeFailure == nil)
        #expect(model.form?.values.type == "other")
        #expect(!model.asksBeforeLeaving)
    }

    @Test
    func aNewSellerIsChosen() async throws {
        let device = try await FormDevice()
        let model = device.open(subject)

        try await model.addSeller(["name": "Corner shop"])

        #expect(model.form?.values.seller == "s1")
        #expect(model.sellerName == "Corner shop")
    }

    // MARK: - The way through the fields

    @Test
    func returnGoesThroughTheFieldsThatAreOpen() async throws {
        let inventories = StubInventories()
        func field(_ id: String, _ kind: CustomFieldKind) -> CustomField {
            CustomField(
                id: id, name: id, kind: kind, options: [], templates: [], itemCount: 0, trashedItemCount: 0,
                draftCount: 0
            )
        }
        inventories.change { $0.customFields = .success([field("a", .money), field("b", .date), field("c", .text)]) }
        let model = try await FormDevice(inventories).open(subject)
        let basics: [FormField] = [
            .name, .quantity, .brand, .model, .serial, .notes, .custom("a"), .customCurrency("a"), .custom("c")
        ]
        #expect(model.fieldOrder == basics)

        model.view.isPurchaseOpen = true
        model.view.isMoreOpen = true
        #expect(
            model.fieldOrder == basics + [
                .price, .currency, .value, .shortName, .moreSerials, .partNumbers, .webLinks
            ]
        )
        model.change { $0.warranty = "2030-01-31" }
        #expect(model.fieldOrder.contains(.warrantyNotes))
        // Several pieces have no warranty.
        model.change { $0.quantity = "2" }
        #expect(!model.fieldOrder.contains(.warrantyNotes))
    }
}
