import Foundation
import Testing

@testable import InventarioApp
@testable import InventarioCore

@Suite(.timeLimit(.minutes(5)))
struct CameraModelTests {
    private let bench = CameraBench()

    // MARK: - Photos

    @Test
    func aPhotoIsOnTheDeviceAtOnce() async throws {
        let model = bench.open()
        try await bench.start(model)
        model.shoot()
        model.shoot()
        try await wait { model.shots.count == 2 }

        // The app ends, and the camera opens again for the same form.
        let again = bench.open()
        #expect(again.shots == model.shots)
        #expect(again.room == 3)

        model.remove(model.shots[0])
        model.finish()
        try await wait { model.end != nil }
        #expect(try await model.end?.contents() == ["photo 2"])
    }

    /// The shutter does not wait for the photo before.
    @Test
    func thePhotosKeepTheirOrder() async throws {
        let first = Hold()
        bench.device.holds = [first]
        let model = bench.open()
        try await bench.start(model)

        model.shoot()
        #expect(model.canShoot)
        model.shoot()
        try await wait { model.shots.count == 1 }
        #expect(model.underWay == 1)
        first.end()
        try await wait { model.shots.count == 2 }

        model.finish()
        try await wait { model.end != nil }
        #expect(try await model.end?.contents() == ["photo 1", "photo 2"])
    }

    @Test
    func theShutterStopsAtTheLimit() async throws {
        let last = Hold()
        bench.device.holds = [nil, last]
        let model = bench.open(.attach(isDocument: false), limit: 2)
        try await bench.start(model)
        for _ in 1...4 { model.shoot() }
        try await wait { model.shots.count == 1 }

        #expect(bench.device.shots == 2)
        #expect(!model.canShoot && model.room == 0)
        last.end()
        try await wait { model.shots.count == 2 }
        #expect(!model.canShoot)
        model.remove(model.shots[0])
        #expect(model.canShoot)
    }

    /// The person presses the shutter and then "Use 1 photo" before the photo is there.
    @Test
    func theEndWaitsForTheLastPhoto() async throws {
        let hold = Hold()
        bench.device.holds = [hold]
        let model = bench.open()
        try await bench.start(model)
        model.shoot()
        model.finish(with: [.sample()])
        #expect(model.isEnding && model.end == nil)
        model.close()
        #expect(model.end == nil)

        hold.end()
        try await wait { model.end != nil }

        #expect(try await model.end?.contents() == ["photo 1", "picture"])
    }

    @Test
    func aPhotoThatFailsSaysSoAndTheCameraGoesOn() async throws {
        bench.device.failure = .camera
        let model = bench.open()
        try await bench.start(model)
        model.shoot()
        model.finish()
        try await wait { !model.isEnding && model.underWay == 0 }

        #expect(model.problem.value == .camera)
        #expect(model.end == nil)
        #expect(bench.folder.shots().isEmpty)
        bench.device.failure = nil
        model.shoot()
        try await wait { model.shots.count == 1 }
    }

    @Test
    func theEndWithoutUseDeletesThePhotos() async throws {
        let late = Hold()
        bench.device.holds = [nil, late]
        let model = bench.open()
        try await bench.start(model)
        model.shoot()
        try await wait { model.shots.count == 1 }
        model.shoot()
        model.close()
        #expect(bench.folder.shots().isEmpty)

        late.end()
        try await wait { model.underWay == 0 }

        #expect(bench.folder.shots().isEmpty)
    }

    @Test
    func photosOfADocumentBelongToTheDocuments() async throws {
        let model = bench.open(.attach(isDocument: true))
        try await bench.start(model)
        model.shoot()
        model.finish(with: [.sample()])
        try await wait { model.end != nil }

        #expect(try await model.end?.contents() == ["photo 1, a document", "picture, a document"])
    }

    // MARK: - The camera

    @Test
    func theSystemAsksOnce() async throws {
        bench.device.access = .unasked
        bench.device.answer = .denied
        let model = bench.open()
        await model.run()
        #expect(model.sight == .denied)
        #expect(!model.canShoot)

        // The person has turned the access on in Settings.
        bench.device.access = .granted
        try await bench.start(model)
        #expect(model.canShoot)
    }

    @Test
    func aDeviceWithoutACameraTakesPicturesFromElsewhere() async throws {
        bench.device.isThere = false
        let model = bench.open()
        await model.run()
        #expect(model.sight == .missing)
        #expect(bench.device.runs == 0)

        model.finish(with: [.sample()])
        try await wait { model.end != nil }
        #expect(try await model.end?.contents() == ["picture"])
    }

    /// A call comes in.
    @Test
    func thePhotosStayWhenTheCameraIsInterrupted() async throws {
        let model = bench.open()
        try await bench.start(model)
        model.switchLight()
        #expect(bench.device.isLit)
        model.shoot()
        try await wait { model.shots.count == 1 }

        bench.device.tell(.interrupted)
        try await wait { model.sight == .missing }
        #expect(!model.canShoot && !model.isLit)
        #expect(model.shots.count == 1)

        bench.device.tell(.live(CameraAbilities()))
        try await wait { model.canShoot }
    }

    @Test
    func theZoomStaysWithinTheLens() async throws {
        let model = bench.open()
        try await bench.start(model)
        for (asked, given) in [(3, 3), (20, 8), (0.1, 0.5)] as [(CGFloat, CGFloat)] {
            model.zoom(to: asked)
            #expect(model.zoom == given)
            #expect(bench.device.zoom == given)
        }
    }

    // MARK: - Labels

    @Test
    func aLabelIsOnlyAnOfferWhileThePersonTakesPhotos() async throws {
        let model = bench.open()
        try await bench.start(model)
        bench.device.tell(.code("https://other.example"))
        bench.device.tell(.code("item-1"))
        try await wait { model.found.value == .item("item-1") }
        #expect(model.end == nil && model.problem.value == nil)

        model.shoot()
        #expect(model.found.value == nil)
        bench.device.tell(.code("item-1"))
        try await wait { model.shots.count == 1 }
        #expect(model.found.value == nil)
        #expect(!model.canChangeMode)

        model.remove(model.shots[0])
        bench.device.tell(.code("area-1"))
        try await wait { model.found.value != nil }
        model.openFound()
        #expect(model.end?.label == .area("area-1"))
    }

    @Test
    func aLabelOpensAtOnceWhenThePersonLooksForOne() async throws {
        let model = bench.open(.label)
        try await bench.start(model)
        #expect(!model.canShoot)
        bench.device.tell(.code("https://other.example"))
        try await wait { model.problem.value == .label }
        #expect(model.end == nil)

        bench.device.tell(.code("item-1"))
        try await wait { model.end != nil }
        #expect(model.end?.label == .item("item-1"))
    }

    @Test
    func aCameraForAnItemTakesNoNoticeOfLabels() async throws {
        let model = bench.open(.attach(isDocument: false))
        try await bench.start(model)
        bench.device.tell(.code("item-1"))
        bench.device.tell(.light(isOn: true))
        try await wait { model.isLit }

        #expect(model.found.value == nil)
    }

    @Test
    func aPictureWithoutALabelSaysSo() async throws {
        let model = bench.open(.label)
        model.read {
            let file = TemporaryFile.picked.url()
            try Data("no picture".utf8).write(to: file)
            return file
        }
        #expect(model.isOver)
        try await wait { !model.isOver }

        #expect(model.problem.value == .label)
        model.read { throw Failure.network }
        try await wait { model.problem.value == .network }
    }

    @Test
    func whatIsShownGoesAwayAfterItsTime() async throws {
        let value = Fading<Int>(.milliseconds(300))
        #expect(value.show(1))
        let start = ContinuousClock.now
        // The code stays in view for a while.
        while start.duration(to: .now) < .milliseconds(500) {
            #expect(!value.show(1))
            try await Task.sleep(for: .milliseconds(10))
        }
        #expect(value.value == 1)
        try await wait { value.value == nil }
        #expect(start.duration(to: .now) >= .milliseconds(700))
        #expect(value.show(1))
    }
}

/// The camera for a new item, and the form after it.
@Suite(.timeLimit(.minutes(5)))
struct ItemScanTests {
    private let camera = StubCamera()

    private func scan(on device: FormDevice, area: String? = nil) async throws -> ItemScan {
        let scan = ItemScan(
            in: device.workspace, area: area, device: camera, store: device.store, captures: device.captures
        )
        Task { await scan.camera.run() }
        try await wait { scan.camera.sight == .live }
        return scan
    }

    @Test
    func theFormComesBackWhenTheAppEndsInTheCamera() async throws {
        let device = try await FormDevice()
        let scan = try await scan(on: device, area: "a1")
        #expect(device.store.reopened(in: "home") == nil)
        for _ in 1...3 { scan.camera.shoot() }
        try await wait { scan.camera.shots.count == 3 }

        let subject = try #require(device.store.reopened(in: "home"))
        let model = device.open(subject)
        try await wait { model.form?.files.count == 3 }

        #expect(model.form?.values.area == "a1")
        #expect(model.form?.files.map(\.title) == ["Photo.jpg", "Photo.jpg", "Photo.jpg"])
        let texts = try model.form?.files.map { try String(contentsOf: model.copy.file($0.id), encoding: .utf8) }
        #expect(texts == ["photo 1", "photo 2", "photo 3"])
        try await wait { device.captures.folder(for: subject).shots().isEmpty }
    }

    @Test(arguments: [true, false])
    func noFormIsLeftWithoutPhotos(closes: Bool) async throws {
        let device = try await FormDevice()
        let scan = try await scan(on: device)
        scan.camera.shoot()
        try await wait { scan.camera.shots.count == 1 }
        #expect(device.store.reopened(in: "home") != nil)

        if closes { scan.camera.close() } else { scan.camera.remove(scan.camera.shots[0]) }

        #expect(device.store.reopened(in: "home") == nil)
        guard !closes else { return }
        scan.camera.shoot()
        try await wait { scan.camera.shots.count == 1 }
        #expect(device.store.reopened(in: "home") != nil)
    }

    @Test
    func theFormGetsThePhotosAndWhatWasPicked() async throws {
        let device = try await FormDevice()
        let scan = try await scan(on: device)
        scan.camera.shoot()
        scan.camera.finish(with: [.sample()])
        try await wait { scan.camera.end != nil }
        guard case .files(_, let picked) = scan.camera.end else { return }
        let start = scan.start(with: picked)

        let model = device.open(.new(start.id), start: start)
        try await wait { model.form?.files.count == 2 }

        #expect(model.form?.files.map(\.title) == ["Photo.jpg", "Bike.jpg"])
    }

    @Test
    func whoeverCannotAddItemsReadsLabels() async throws {
        let device = try await FormDevice()
        device.workspace.update(.sample("home", role: .viewer), among: [])

        #expect(try await scan(on: device).camera.purpose == .label)
    }

    @Test
    func onlyALabelOfThisInventoryCounts() async throws {
        let workspace = try await FormDevice().workspace
        let server = workspace.connection.endpoint.origin

        #expect(workspace.target(ofLabel: "\(server)/g/home/commodities/7") == .item("7"))
        #expect(workspace.target(ofLabel: "\(server)/g/home/areas/a1") == .area("a1"))
        #expect(workspace.target(ofLabel: "\(server)/g/office/commodities/7") == nil)
        #expect(workspace.target(ofLabel: "https://other.example/g/home/commodities/7") == nil)
    }

    /// The signed-in person sees nothing of a route in a file, and the files in it are gone after a restart.
    @Test
    func aRouteForgetsItsFiles() throws {
        let route = Route.newItem(NewItem(area: "a1", files: Handover([.sample()])))
        let again = try JSONDecoder().decode(Route.self, from: JSONEncoder().encode(route))

        #expect(again == route)
        guard case .newItem(let start) = again else { return }
        #expect(start.files.files.isEmpty)
    }
}
