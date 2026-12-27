import InventarioCore
import Observation

/// What a form asks the server for.
protocol ItemFormService: Sendable {
    func form(for subject: ItemForm.Subject, in inventory: Inventory) async throws -> ItemForm
    func files(ofDraft id: ItemDraft.ID, in inventory: Inventory) async throws -> [Attachment]
    func save(_ form: ItemForm, _ errand: FormErrand) async throws -> Item.ID
    func saveDraft(_ form: ItemForm, _ errand: FormErrand) async throws
    func itemTypes(of inventory: Inventory) async throws -> [ItemType]
    func addSeller(_ values: [String: String], in inventory: Inventory) async throws -> Seller
    func item(_ id: Item.ID, in inventory: Inventory) async throws -> Item
    func recognize(_ form: ItemForm, _ errand: FormErrand) async throws -> [ScannedProduct]
    func startReview(of form: ItemForm, _ errand: FormErrand) async throws -> String
}

extension Connection: ItemFormService {}

/// The form for an item. Every change is on the device at once, so the form is there again after a restart.
@Observable
final class FormModel {
    /// How a form ends.
    enum End: Equatable {
        case item(Item.ID)
        case draft
        /// The server makes a draft for each product on the photos.
        case review
    }

    /// Nil until the item or the draft is there.
    var form: ItemForm? { didSet { if form != oldValue { keep() } } }
    /// What is open, and what was typed there.
    var view = FormView() { didSet { if view != oldValue { keep() } } }
    private(set) var loadFailure: Failure?
    /// The save that is under way.
    let submission = Submission()
    /// Why the server did not take the form. The form says what the person can do.
    var refusal: FormRefusal?
    /// The field that the person has to look at before the form can be saved.
    private(set) var asked: FormField?
    /// The field that gets the keyboard next. It becomes nil when the field has it.
    var wish: FormField?
    /// Why there are no types to choose from.
    private(set) var typeFailure: Failure?
    /// The files whose copies are being made.
    var copying: [FormFile.ID] = []
    /// Why the last file could not be added.
    var fileFailure: Failure?
    /// The files that the draft has on the server.
    private(set) var draftFiles: [Attachment] = []
    /// Why the photos could not be recognized.
    var recognitionFailure: Failure?
    /// Set once. The form is no longer on the device then.
    private(set) var end: End?

    let subject: ItemForm.Subject
    @ObservationIgnored let workspace: Workspace
    @ObservationIgnored let copy: FormCopy
    /// Where the camera keeps its photos for this form until the form has them.
    @ObservationIgnored let captures: CaptureFolder
    @ObservationIgnored let service: any ItemFormService
    /// The way to more files that the person has begun.
    let attaching = Attaching()
    /// The field that has the keyboard.
    @ObservationIgnored var focus: FormField?
    @ObservationIgnored var recognition: Task<Void, Never>?
    /// Whether the form was open before the app or its page went away.
    @ObservationIgnored private(set) var isRestored = false
    @ObservationIgnored private(set) var isOver = false
    /// Makes the copies, one after the other.
    @ObservationIgnored var copies: Task<Void, Never>?
    @ObservationIgnored var copyWork: [FormFile.ID: Task<StagedFile, any Error>] = [:]
    /// The types and sellers that the lists of the workspace do not have yet.
    private var types: [ItemType] = []
    private var newSellers: [Seller] = []

    /// `start` says what a new item begins with. `store` and `captures` are for tests.
    init(
        _ subject: ItemForm.Subject, start: NewItem? = nil, in workspace: Workspace,
        service: (any ItemFormService)? = nil, store: FormStore? = nil, captures: CaptureStore? = nil
    ) {
        self.subject = subject
        self.workspace = workspace
        self.service = service ?? workspace.connection
        copy = (store ?? .ofThisApp(workspace)).copy(of: subject, in: workspace.inventory.id)
        self.captures = (captures ?? .ofThisApp(workspace)).folder(for: subject)
        if let stored = copy.read() {
            isRestored = true
            (form, view) = (stored.form, stored.view)
            copy.removeFiles(except: stored.form.files)
        } else if case .new(let id) = subject {
            form = ItemForm(new: id, area: start?.area, currency: workspace.inventory.currency)
            keep()
        }
        fill()
        // They are also there when the app has ended while the camera was open.
        add(self.captures.shots().map(PickedFile.shot) + (start?.files.files ?? []))
        if form?.recognized?.state == .running { recognize() }
    }

    // MARK: - What the form shows

    var context: FormContext {
        FormContext(
            currency: workspace.inventory.currency, types: workspace.itemTypes.isEmpty ? types : workspace.itemTypes,
            fields: workspace.customFields
        )
    }

    var sellers: [Seller] {
        workspace.sellers + newSellers.filter { new in !workspace.sellers.contains { $0.id == new.id } }
    }

    var isBusy: Bool { submission.isBusy }
    /// Whether the values can be changed. After a request without an answer they have to stay as they were sent.
    var isEditable: Bool { !isBusy && form?.isPromoting == false }
    /// Whether the next try goes on with what the last one has begun.
    var triesAgain: Bool { form.map { $0.isPromoting || $0.waitsForFiles } ?? false }
    /// Whether closing the form asks first.
    var asksBeforeLeaving: Bool { form?.isEdited == true || !copying.isEmpty || view.seller != nil }

    func problem(of field: FormField) -> FormProblem? { form?.problem(of: field, in: context) }

    // MARK: - Loading

    /// Loads what is missing, and follows the lists of the inventory as long as its task runs.
    func run() async {
        if let form, form.areValuesSaved, form.files.isEmpty {
            // The app has ended after the save and before the page of the item. Nothing is sent now.
            if let id = try? await service.save(form, errand) { return finish(.item(id)) }
        }
        // Without a network, the load can take longer than the person looks at the form.
        async let settled: Void = settle()
        await load()
        async let files: Void = loadDraftFiles()
        for await _ in Observations({ [workspace] in (workspace.itemTypes, workspace.customFields) }) { fill() }
        _ = await (settled, files)
    }

    func load() async {
        loadFailure = nil
        do {
            if form == nil {
                let form = try await service.form(for: subject, in: workspace.inventory)
                // A field or a choice can be newer than the list that the app has.
                if form.hasUnknownField(in: context) || !workspace.hasLoadedCustomFields { await workspace.loadLists() }
                guard !Task.isCancelled else { return }
                view.isPurchaseOpen = form.values.hasPurchase
                view.isMoreOpen = form.values.hasMore
                self.form = form
            }
            await loadTypes()
        } catch {
            if !Task.isCancelled { loadFailure = error as? Failure ?? .unexpected }
        }
    }

    /// Loads the types when the workspace has none. A form without them cannot be saved.
    func loadTypes() async {
        guard context.types.isEmpty else { return fill() }
        typeFailure = nil
        do {
            types = try await service.itemTypes(of: workspace.inventory)
            if types.isEmpty { typeFailure = .unexpected }
        } catch {
            if !Task.isCancelled { typeFailure = error as? Failure ?? .unexpected }
        }
        fill()
    }

    private func loadDraftFiles() async {
        guard case .draft(let id) = subject else { return }
        draftFiles = (try? await service.files(ofDraft: id, in: workspace.inventory)) ?? []
    }

    /// The device counts how often a form comes back, because one could end the app each time. This one does not.
    private func settle() async {
        guard (try? await Task.sleep(for: .seconds(2))) != nil else { return }
        copy.hasStayed()
        keep()
    }

    func fill() {
        if let form {
            var next = form
            next.fill(in: context)
            // The types can come after the answer about the photos.
            next.suggest(leaving: .type, in: context)
            next.fill(in: context)
            self.form = next
        }
        if !context.types.isEmpty { typeFailure = nil }
    }

    // MARK: - What the person does

    func change(_ body: (inout FormValues) -> Void) {
        guard isEditable, let form else { return }
        var next = form
        body(&next.values)
        guard next != form else { return }
        next.note(changesSince: form.values)
        self.form = next
        submission.reset()
        // The person has done something about it. What somebody else has changed stays to be read.
        if refusal == .oneUnit { refusal = nil }
    }

    func choose(type slug: String) {
        change { $0.type = slug }
        // Also the one that it was before is their choice now.
        form?.note(writtenIn: [.type])
        fill()
    }

    func addSeller(_ values: [String: String]) async throws {
        let seller = try await service.addSeller(values, in: workspace.inventory)
        newSellers.append(seller)
        change { $0.seller = seller.id }
        workspace.reload()
    }

    /// The name of the item that a custom field leads to.
    func name(ofItem id: Item.ID) async -> String? {
        try? await service.item(id, in: workspace.inventory).name
    }

    // MARK: - The end

    /// Saves the form, or goes to the field that needs attention first and returns it.
    @discardableResult
    func save() -> FormField? {
        guard !isBusy else { return nil }
        if let focus { leave(focus) }
        guard let form else { return nil }
        asked = triesAgain ? nil : form.firstProblem(in: context)
        if let asked {
            switch asked {
            case .type: if !context.types.isEmpty { view.sheet = .type }
            case .price, .currency, .value: view.isPurchaseOpen = true
            case .webLinks: view.isMoreOpen = true
            default: break
            }
            wish = asked
            problem(of: asked)?.text(currency: context.currency).announce()
            return asked
        }
        send { [self] form in .item(try await service.save(form, errand)) }
        return nil
    }

    /// Keeps the form in the inbox. It needs no value, because a draft can be anything.
    func saveDraft() {
        guard !isBusy else { return }
        asked = nil
        send { [self] form in
            try await service.saveDraft(form, errand)
            return .draft
        }
    }

    func send(_ request: @escaping (ItemForm) async throws -> End) {
        refusal = nil
        fileFailure = nil
        stopRecognition()
        submission.run { [self] in
            // A photo can still come from iCloud.
            for await isReady in Observations({ [self] in copying.isEmpty }) where isReady { break }
            guard let form else { throw CancellationError() }
            do {
                return try await request(form)
            } catch let refusal as FormRefusal {
                self.refusal = refusal
                if refusal == .oneUnit { wish = .quantity }
                throw CancellationError()
            }
        } onSuccess: { [self] in
            finish($0)
        }
    }

    var errand: FormErrand {
        FormErrand(
            inventory: workspace.inventory, owner: workspace.owner, context: context, copy: { [copy] in copy.file($0) },
            keep: { [weak self] in try await self?.advance(to: $0) }
        )
    }

    /// Takes over what a step of the save has found out.
    private func advance(to form: ItemForm) async throws {
        self.form = form
        try await copy.store(form, view)
    }

    private func finish(_ end: End) {
        discard()
        self.end = end
    }

    /// Forgets the form and its files.
    func discard() {
        isOver = true
        recognition?.cancel()
        copy.remove()
        captures.removeAll()
    }

    private func keep() {
        if !isOver, let form { copy.keep(form, view) }
    }
}

extension FormStore {
    /// The forms of the signed-in person. An operator who acts as somebody else leaves nothing behind.
    static func ofThisApp(_ workspace: Workspace) -> FormStore {
        workspace.active.isBorrowed ? FormStore(borrowedIn: borrowed) : FormStore(.ofThisApp, of: workspace.owner)
    }

    private static let borrowed = TemporaryFile.picked.url()
}
