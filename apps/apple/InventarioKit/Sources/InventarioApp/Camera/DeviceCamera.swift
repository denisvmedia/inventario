import AVFoundation
import InventarioCore
import Synchronization
import UIKit

/// The camera of this iPhone or iPad.
final class DeviceCamera: CameraDevice {
    private let capture = Capture()
    private weak var preview: Preview?
    private var turning: Turning?

    var isThere: Bool { Capture.device != nil }

    var access: CameraAccess { Self.accessNow }

    static var accessNow: CameraAccess {
        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .authorized: .granted
        case .notDetermined: .unasked
        default: .denied
        }
    }

    func ask() async -> Bool { await AVCaptureDevice.requestAccess(for: .video) }

    func run() -> AsyncStream<CameraNews> {
        let (stream, news) = AsyncStream.makeStream(of: CameraNews.self)
        let work = Task { [capture] in
            guard let abilities = await capture.start(news) else {
                news.yield(.interrupted)
                return
            }
            // The preview has its connection only now.
            if let device = Capture.device, let layer = preview?.video {
                turning = Turning(device, layer) { news.yield(.turned(isUpright: $0)) }
            }
            news.yield(.live(abilities))
            // On an iPad with another app next to this one, that is so from the start.
            if await capture.isInterrupted { news.yield(.interrupted) }
        }
        news.onTermination = { [capture] _ in
            work.cancel()
            Task { await capture.stop() }
        }
        return stream
    }

    func shoot() async throws -> Data { try await capture.shoot(turned: turning?.angleOfPhoto) }

    func setLight(_ isOn: Bool) { Task { await capture.setLight(isOn) } }

    func setZoom(_ factor: CGFloat) { Task { await capture.setZoom(factor) } }

    func focus(at place: CGPoint) {
        guard let point = preview?.video?.captureDevicePointConverted(fromLayerPoint: place) else { return }
        Task { await capture.focus(at: point) }
    }

    func makePreview() -> UIView {
        let preview = Preview()
        preview.video?.session = capture.session
        // It fills its frame, which has the shape of the photo.
        preview.video?.videoGravity = .resizeAspectFill
        self.preview = preview
        return preview
    }

    private final class Preview: UIView {
        override static var layerClass: AnyClass { AVCaptureVideoPreviewLayer.self }
        var video: AVCaptureVideoPreviewLayer? { layer as? AVCaptureVideoPreviewLayer }
    }
}

/// Keeps the live picture and the photos upright, however the device is held.
private final class Turning {
    private let coordinator: AVCaptureDevice.RotationCoordinator
    private weak var preview: AVCaptureVideoPreviewLayer?
    private let tell: (_ isUpright: Bool) -> Void
    private var observation: NSKeyValueObservation?

    init(
        _ device: AVCaptureDevice, _ preview: AVCaptureVideoPreviewLayer,
        tell: @escaping (_ isUpright: Bool) -> Void
    ) {
        coordinator = AVCaptureDevice.RotationCoordinator(device: device, previewLayer: preview)
        self.preview = preview
        self.tell = tell
        observation = coordinator.observe(\.videoRotationAngleForHorizonLevelPreview) { [weak self] _, _ in
            // The coordinator tells about changes on the main queue.
            MainActor.assumeIsolated { self?.turn() }
        }
        turn()
    }

    /// How far a photo has to be turned.
    var angleOfPhoto: CGFloat { coordinator.videoRotationAngleForHorizonLevelCapture }

    private func turn() {
        let angle = coordinator.videoRotationAngleForHorizonLevelPreview
        if let connection = preview?.connection, connection.isVideoRotationAngleSupported(angle) {
            connection.videoRotationAngle = angle
        }
        tell(angle == 90 || angle == 270)
    }
}

/// The session of the camera. All of it is on one queue, because starting a camera takes a moment.
private actor Capture {
    /// The preview shows it. AVFoundation lets a layer do that on the main thread.
    nonisolated(unsafe) let session = AVCaptureSession()
    private let queue = DispatchSerialQueue(label: "camera")
    nonisolated var unownedExecutor: UnownedSerialExecutor { queue.asUnownedSerialExecutor() }

    private let photos = AVCapturePhotoOutput()
    private let codes = AVCaptureMetadataOutput()
    private var device: AVCaptureDevice?
    private var reader: Reader?
    private var receivers: [Int64: Receiver] = [:]
    private var observations: [any NSObjectProtocol] = []
    private var lightObservation: NSKeyValueObservation?

    /// The camera at the back. The one with two lenses changes to the wide one by itself when a small label is close.
    /// A device without a camera at the back has at least the one at the front.
    static var device: AVCaptureDevice? {
        AVCaptureDevice.default(.builtInDualWideCamera, for: .video, position: .back)
            ?? AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .back)
            ?? AVCaptureDevice.default(for: .video)
    }

    /// Nil when the camera cannot be used.
    func start(_ news: AsyncStream<CameraNews>.Continuation) -> CameraAbilities? {
        guard let device = Self.device, configure(device) else { return nil }
        self.device = device
        // One with a wide lens begins there, and the view of the main lens is the usual one.
        change { $0.videoZoomFactor = mainFactor }
        let abilities = CameraAbilities(hasLight: device.hasTorch, zoom: zoomRange)
        let reader = Reader(news)
        self.reader = reader
        codes.setMetadataObjectsDelegate(reader, queue: queue)
        lightObservation = device.observe(\.isTorchActive, options: .new) { device, _ in
            news.yield(.light(isOn: device.isTorchActive))
        }
        observe(AVCaptureSession.wasInterruptedNotification) { _ in news.yield(.interrupted) }
        observe(AVCaptureSession.interruptionEndedNotification) { _ in news.yield(.live(abilities)) }
        observe(AVCaptureSession.runtimeErrorNotification) { [weak self] _ in
            news.yield(.interrupted)
            Task { if await self?.restart() == true { news.yield(.live(abilities)) } }
        }
        observe(AVCaptureDevice.subjectAreaDidChangeNotification) { [weak self] _ in
            Task { await self?.focusByItself() }
        }
        session.startRunning()
        return session.isRunning || session.isInterrupted ? abilities : nil
    }

    var isInterrupted: Bool { session.isInterrupted }

    func stop() {
        observations.forEach(NotificationCenter.default.removeObserver)
        observations = []
        lightObservation = nil
        // That also turns off the light.
        session.stopRunning()
    }

    /// The system ends a session for example when its media services start again.
    private func restart() -> Bool {
        session.startRunning()
        return session.isRunning
    }

    private func observe(_ name: Notification.Name, _ act: @escaping @Sendable (Notification) -> Void) {
        observations.append(NotificationCenter.default.addObserver(forName: name, object: nil, queue: nil, using: act))
    }

    private func configure(_ device: AVCaptureDevice) -> Bool {
        // The screen can start the camera again.
        if !session.inputs.isEmpty { return true }
        session.beginConfiguration()
        defer { session.commitConfiguration() }
        // Photos in 4:3, in the size that the camera has them.
        session.sessionPreset = .photo
        guard let input = try? AVCaptureDeviceInput(device: device), session.canAddInput(input),
            session.canAddOutput(photos)
        else { return false }
        session.addInput(input)
        session.addOutput(photos)
        // The shutter takes the picture of the moment in which it is pressed, and it is free again at once.
        photos.isResponsiveCaptureEnabled = photos.isResponsiveCaptureSupported
        photos.isFastCapturePrioritizationEnabled = photos.isFastCapturePrioritizationSupported
        if session.canAddOutput(codes) {
            session.addOutput(codes)
            codes.metadataObjectTypes = codes.availableMetadataObjectTypes.filter { $0 == .qr }
        }
        return true
    }

    // MARK: - Photos

    /// `angle` is how far the photo has to be turned to be upright.
    func shoot(turned angle: CGFloat?) async throws -> Data {
        guard session.isRunning, !session.isInterrupted, let connection = photos.connection(with: .video) else {
            throw Failure.camera
        }
        if let angle, connection.isVideoRotationAngleSupported(angle) { connection.videoRotationAngle = angle }
        let settings = AVCapturePhotoSettings(format: [AVVideoCodecKey: AVVideoCodecType.jpeg])
        settings.photoQualityPrioritization = .balanced
        let id = settings.uniqueID
        defer { receivers[id] = nil }
        return try await withCheckedThrowingContinuation { continuation in
            // The output does not keep the receiver.
            let receiver = Receiver(continuation)
            receivers[id] = receiver
            photos.capturePhoto(with: settings, delegate: receiver)
        }
    }

    // MARK: - Light, zoom and focus

    func setLight(_ isOn: Bool) {
        change { if $0.hasTorch, $0.isTorchAvailable { $0.torchMode = isOn ? .on : .off } }
    }

    func setZoom(_ factor: CGFloat) {
        let range = zoomRange
        change { $0.videoZoomFactor = min(max(factor, range.lowerBound), range.upperBound) * mainFactor }
    }

    /// The zoom factor at which the device shows the view of its main lens.
    private var mainFactor: CGFloat { 1 / (device?.displayVideoZoomFactorMultiplier ?? 1) }

    /// Beyond ten times, a photo has too few pixels to read anything on it.
    private var zoomRange: ClosedRange<CGFloat> {
        guard let device else { return 1...1 }
        let least = device.minAvailableVideoZoomFactor / mainFactor
        return least...max(least, min(device.maxAvailableVideoZoomFactor / mainFactor, 10))
    }

    func focus(at point: CGPoint) {
        change { device in
            if device.isFocusPointOfInterestSupported, device.isFocusModeSupported(.autoFocus) {
                device.focusPointOfInterest = point
                device.focusMode = .autoFocus
            }
            if device.isExposurePointOfInterestSupported, device.isExposureModeSupported(.continuousAutoExposure) {
                device.exposurePointOfInterest = point
                device.exposureMode = .continuousAutoExposure
            }
            // When something else comes into view, the camera focuses by itself again.
            device.isSubjectAreaChangeMonitoringEnabled = true
        }
    }

    private func focusByItself() {
        change { device in
            let center = CGPoint(x: 0.5, y: 0.5)
            if device.isFocusPointOfInterestSupported, device.isFocusModeSupported(.continuousAutoFocus) {
                device.focusPointOfInterest = center
                device.focusMode = .continuousAutoFocus
            }
            if device.isExposurePointOfInterestSupported { device.exposurePointOfInterest = center }
            device.isSubjectAreaChangeMonitoringEnabled = false
        }
    }

    private func change(_ body: (AVCaptureDevice) -> Void) {
        guard let device, (try? device.lockForConfiguration()) != nil else { return }
        body(device)
        device.unlockForConfiguration()
    }
}

/// Tells the texts of the QR codes in view.
private nonisolated final class Reader: NSObject, AVCaptureMetadataOutputObjectsDelegate, Sendable {
    private let news: AsyncStream<CameraNews>.Continuation

    init(_ news: AsyncStream<CameraNews>.Continuation) { self.news = news }

    func metadataOutput(
        _ output: AVCaptureMetadataOutput, didOutput objects: [AVMetadataObject], from connection: AVCaptureConnection
    ) {
        for text in objects.compactMap({ ($0 as? AVMetadataMachineReadableCodeObject)?.stringValue }) {
            news.yield(.code(text))
        }
    }
}

/// Waits for one photo.
private nonisolated final class Receiver: NSObject, AVCapturePhotoCaptureDelegate, Sendable {
    private let photo = Mutex<Data?>(nil)
    private let continuation: CheckedContinuation<Data, any Error>

    init(_ continuation: CheckedContinuation<Data, any Error>) { self.continuation = continuation }

    /// The data is the file as the camera has made it. Nothing is decoded.
    func photoOutput(
        _ output: AVCapturePhotoOutput, didFinishProcessingPhoto photo: AVCapturePhoto, error: (any Error)?
    ) {
        let data = photo.fileDataRepresentation()
        self.photo.withLock { $0 = data }
    }

    /// This always comes last, and once.
    func photoOutput(
        _ output: AVCapturePhotoOutput, didFinishCaptureFor settings: AVCaptureResolvedPhotoSettings,
        error: (any Error)?
    ) {
        if let data = photo.withLock({ $0 }), error == nil {
            continuation.resume(returning: data)
        } else {
            continuation.resume(throwing: Failure.camera)
        }
    }
}
