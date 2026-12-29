import Foundation
import InventarioCore
import Observation

/// What the person has done with the camera.
enum CameraEnd {
    /// The photos in their order, and what the person has picked.
    case files([CaptureFolder.Shot], picked: [PickedFile])
    case label(ItemLabel.Target)
    /// They want the form without photos.
    case byHand
    case closed
}

/// The camera: what it shows, the photos that it has taken, and the labels that it sees.
@Observable
final class CameraModel {
    enum Purpose: Equatable {
        /// Photos for a new item, and labels.
        case newItem
        /// Photos for something that is there. `isDocument` says that they belong to the documents.
        case attach(isDocument: Bool)
        /// Labels only.
        case label
    }

    /// What is in the place of the live picture.
    enum Sight: Equatable {
        case starting, live, denied, missing

        var hasPicture: Bool { self == .starting || self == .live }
    }

    let purpose: Purpose
    /// The most photos of one use.
    let limit: Int
    /// Whether it looks for labels and takes no photos.
    var readsLabels: Bool {
        didSet {
            found.hide()
            problem.hide()
        }
    }

    private(set) var sight = Sight.starting
    private(set) var abilities = CameraAbilities()
    private(set) var isUpright: Bool?
    private(set) var isLit = false
    private(set) var zoom: CGFloat = 1
    private(set) var shots: [CaptureFolder.Shot]
    /// How many photos the camera is still working on.
    private(set) var underWay = 0
    /// How often the person has pressed the shutter.
    private(set) var presses = 0
    /// Whether the person has finished and something is not there yet.
    private(set) var isEnding = false
    /// Set once.
    private(set) var end: CameraEnd?
    /// A label in view while the person takes photos.
    let found: Fading<ItemLabel.Target>
    let problem: Fading<Failure>

    let device: any CameraDevice
    let folder: CaptureFolder
    /// What a code points to in the open inventory.
    @ObservationIgnored private let label: (String) -> ItemLabel.Target?
    /// Is told when the first photo is there, and when the last one is gone.
    @ObservationIgnored private let hasPhotos: (Bool) -> Void
    @ObservationIgnored private var lastNumber: Int
    @ObservationIgnored private var work: [Task<Void, Never>] = []

    /// Photos that are in `folder` already are those of a camera that was open when the app ended.
    init<C: Clock>(
        _ purpose: Purpose, limit: Int, device: any CameraDevice, folder: CaptureFolder,
        clock: C = ContinuousClock(), label: @escaping (String) -> ItemLabel.Target? = { _ in nil },
        hasPhotos: @escaping (Bool) -> Void = { _ in }
    ) where C.Instant == ContinuousClock.Instant {
        self.purpose = purpose
        self.limit = limit
        self.device = device
        self.folder = folder
        self.label = label
        self.hasPhotos = hasPhotos
        readsLabels = purpose == .label
        shots = folder.shots()
        lastNumber = 0
        found = Fading(.seconds(6), clock: clock)
        problem = Fading(.seconds(3.5), clock: clock)
        lastNumber = shots.last?.number ?? 0
    }

    // MARK: - The camera

    /// Runs the camera until its task ends.
    func run() async {
        guard device.isThere else { return sight = .missing }
        switch device.access {
        case .granted: break
        case .denied: return sight = .denied
        case .unasked: guard await device.ask() else { return sight = .denied }
        }
        if sight != .live { sight = .starting }
        for await news in device.run() { take(news) }
    }

    private func take(_ news: CameraNews) {
        switch news {
        case .live(let abilities):
            self.abilities = abilities
            sight = .live
        case .interrupted:
            sight = .missing
            isLit = false
        case .light(let isOn): isLit = isOn
        case .turned(let isUpright): self.isUpright = isUpright
        case .code(let text): see(text)
        }
    }

    func switchLight() {
        isLit.toggle()
        device.setLight(isLit)
    }

    func zoom(to factor: CGFloat) {
        let new = min(max(factor, abilities.zoom.lowerBound), abilities.zoom.upperBound)
        guard new != zoom else { return }
        zoom = new
        device.setZoom(new)
    }

    // MARK: - Photos

    /// How many photos and files the person can still add.
    var room: Int { max(0, limit - shots.count - underWay) }
    var canShoot: Bool { sight == .live && !readsLabels && room > 0 && !isOver }
    var isOver: Bool { isEnding || end != nil }
    /// While there are photos, a label would lead away from them.
    var canChangeMode: Bool { purpose == .newItem && shots.isEmpty && underWay == 0 }

    /// Takes a photo. The next one can begin at once.
    func shoot() {
        guard canShoot else { return }
        found.hide()
        lastNumber += 1
        presses += 1
        underWay += 1
        let number = lastNumber
        let isDocument = purpose == .attach(isDocument: true)
        work.append(Task {
            do {
                let shot = try await folder.keep(try await device.shoot(), number: number, isDocument: isDocument)
                add(shot)
            } catch {
                tell(error as? Failure ?? .camera)
            }
            underWay -= 1
        })
    }

    private func add(_ shot: CaptureFolder.Shot) {
        // The person has closed the camera in the meantime.
        if case .closed = end { return folder.removeAll() }
        // A later photo can be there first.
        shots.insert(shot, at: shots.firstIndex { $0.number > shot.number } ?? shots.endIndex)
        if shots.count == 1 { hasPhotos(true) }
    }

    func remove(_ shot: CaptureFolder.Shot) {
        guard !isOver else { return }
        shots.removeAll { $0 == shot }
        folder.remove(shot)
        if shots.isEmpty { hasPhotos(false) }
    }

    /// Ends the camera with its photos and with what the person has picked. The last photo can still be on its way.
    func finish(with picked: [PickedFile] = []) {
        guard !isOver else { return }
        isEnding = true
        Task {
            for task in work { await task.value }
            isEnding = false
            // The only photo has failed, and the message says why.
            guard !shots.isEmpty || !picked.isEmpty else { return }
            let isDocument = purpose == .attach(isDocument: true)
            end = .files(shots, picked: isDocument ? picked.map(\.asDocument) : picked)
        }
    }

    func goOnByHand() { if !isOver { end = .byHand } }

    /// Closes the camera and deletes its photos.
    func close() {
        guard !isOver else { return }
        end = .closed
        folder.removeAll()
        if !shots.isEmpty { hasPhotos(false) }
    }

    // MARK: - Labels

    /// A code in view. In the middle of taking photos it is only an offer.
    private func see(_ text: String) {
        guard !isOver else { return }
        let target = label(text)
        if readsLabels {
            if let target { end = .label(target) } else { tell(.label) }
        } else if let target, purpose == .newItem, shots.isEmpty, underWay == 0, found.show(target) {
            LocalizedStringResource.Camera.openFoundLabel.announce()
        }
    }

    func openFound() {
        guard !isOver, let target = found.value else { return }
        end = .label(target)
    }

    /// Looks for a label on a picture. `fetch` gets a copy of it, which can still be in iCloud.
    func read(_ fetch: @escaping () async throws -> URL) {
        guard !isOver else { return }
        isEnding = true
        Task {
            do {
                let file = try await fetch()
                defer { try? FileManager.default.removeItem(at: file) }
                let target = try await CodeReader.texts(in: file).lazy.compactMap(label).first
                isEnding = false
                if let target { end = .label(target) } else { tell(.label) }
            } catch {
                isEnding = false
                tell(PickedFile.failure(error) as? Failure ?? .storage)
            }
        }
    }

    /// Says what is wrong for some seconds.
    func tell(_ failure: Failure) {
        if problem.show(failure) { failure.text.announce() }
    }
}
