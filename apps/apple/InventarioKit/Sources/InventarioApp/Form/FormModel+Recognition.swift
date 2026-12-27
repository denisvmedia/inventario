import Foundation
import InventarioCore

/// What the server finds on the photos of a new item. It runs beside the form, so nobody waits for it.
extension FormModel {
    /// Whether an answer about the photos is on its way, or will be when they are copied.
    var expectsRecognition: Bool {
        guard let form, form.isNew, form.isUnsaved else { return false }
        return form.recognized.map { $0.state == .running } ?? (!copying.isEmpty && form.values.name.isBlank)
    }

    var products: [ScannedProduct] { form?.recognized?.products ?? [] }

    /// Whether the server can make drafts from all files, so that none of them is left behind.
    var canReviewAll: Bool { isEditable && form?.files.allSatisfy(\.isReviewable) == true }

    /// Starts by itself with the first files of a new item, as long as nobody has named it. It does that once.
    func recognizeNewFiles() {
        guard form?.recognized == nil, form?.values.name.isBlank == true else { return }
        recognize()
        // None of the files can be read.
        if form?.recognized == nil, focus == nil { askForTheName() }
    }

    func recognize() {
        guard !isBusy, let form, form.isNew, form.isUnsaved, form.files.contains(where: \.isScannable) else { return }
        recognition?.cancel()
        recognitionFailure = nil
        self.form?.recognized = RecognizedPhotos(.running)
        // The answer can take two minutes.
        let time = BackgroundTime()
        recognition = Task {
            defer { time.end() }
            do {
                let products = try await service.recognize(form, errand)
                if !Task.isCancelled { take(products) }
            } catch {
                if !Task.isCancelled { miss(error) }
            }
        }
    }

    /// The person saves the form, or has taken away the photos.
    func stopRecognition() {
        recognition?.cancel()
        if form?.recognized?.state == .running { form?.recognized = nil }
    }

    /// The app is on the screen again. The system can have ended the request while it was away.
    func returned() {
        if form?.recognized?.state == .failed, recognitionFailure == .network { recognize() }
    }

    private func take(_ products: [ScannedProduct]) {
        guard !products.isEmpty else { return end(.nothing) }
        use(0, of: products)
        guard products.count > 1 else { return LocalizedStringResource.Camera.recognized.announce() }
        LocalizedStringResource.Camera.productsFound(products.count).announce()
        // Whoever is doing something else finds the products in the row at the top.
        if view.sheet == nil, focus == nil, !attaching.isActive { view.sheet = .products }
    }

    private func miss(_ error: any Error) {
        // The session or the inventory has gone. The form comes back with it, and asks again then.
        guard let failure = error as? Failure, failure != .expired else { return }
        recognitionFailure = failure
        end(failure == .scanUnavailable ? .unavailable : .failed)
    }

    /// There is no suggestion, so the person has to fill in the form.
    private func end(_ state: RecognizedPhotos.State) {
        form?.recognized = RecognizedPhotos(state)
        recognitionText?.announce()
        // Nobody wants the keyboard in the middle of something else.
        if form?.isUntouched == true, focus == nil, view.sheet == nil, !attaching.isActive { askForTheName() }
    }

    // MARK: - The suggestions

    /// Puts the values of a product into the form.
    func choose(product index: Int) { use(index, of: products) }

    private func use(_ index: Int, of products: [ScannedProduct]) {
        guard isEditable, var next = form else { return }
        next.use(index, of: products, in: context, tags: workspace.tags, focus: focus)
        next.fill(in: context)
        form = next
        // The person has to see what they should check.
        if isSuggested(in: FormField.purchase) { view.isPurchaseOpen = true }
    }

    /// The person leaves a field.
    func leave(_ field: FormField) {
        guard isEditable, var next = form else { return }
        next.suggest(leaving: field, in: context)
        if next != form { form = next }
    }

    func isSuggested(_ field: FormField) -> Bool { form?.recognized?.suggested.contains(field) == true }
    func isSuggested(in fields: Set<FormField>) -> Bool {
        form?.recognized?.suggested.isDisjoint(with: fields) == false
    }

    /// What the server has said, for the row at the top of the form.
    var recognitionText: LocalizedStringResource? {
        guard let recognized = form?.recognized else { return nil }
        return switch recognized.state {
        case .running: .Camera.recognizing
        case .done:
            recognized.products.count > 1 ? .Camera.productsFound(recognized.products.count) : .Camera.recognized
        case .nothing: .Camera.recognizedNothing
        case .failed: (recognitionFailure ?? .scanFailed).text
        case .unavailable: Failure.scanUnavailable.text
        }
    }

    // MARK: - All products

    /// Hands the photos to the server, which prepares a draft for each product on them.
    func reviewAll() {
        guard canReviewAll else { return }
        view.sheet = nil
        send { [self] form in
            _ = try await service.startReview(of: form, errand)
            return .review
        }
    }

    /// The name is the only field that every item needs. It comes by itself while the photos are recognized.
    func askForTheName() {
        if form?.isNew == true, form?.values.name.isBlank == true, !expectsRecognition { wish = .name }
    }
}

extension FormField {
    /// The fields that are out of sight while their section is closed.
    static let purchase: Set<FormField> = [.price, .currency, .value, .purchased, .seller, .warranty, .warrantyNotes]
    static let more: Set<FormField> = [.shortName, .moreSerials, .partNumbers, .webLinks]
}
