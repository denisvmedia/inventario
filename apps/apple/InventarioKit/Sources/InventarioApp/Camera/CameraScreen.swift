import AVKit
import InventarioCore
import PhotosUI
import SwiftUI

/// The camera over the whole window: the live picture between the buttons that close it and those that take photos. In
/// a wide window they are at its sides, as on a phone that is held with both hands.
struct CameraScreen: View {
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.isLocked) private var isLocked
    /// Goes up when the camera may work now.
    @State private var tries = 0
    @State private var isChoosingPhotos = false
    @State private var isChoosingDocuments = false
    @State private var photos: [PhotosPickerItem] = []
    let model: CameraModel
    let done: (CameraEnd) -> Void

    var body: some View {
        GeometryReader { window in
            let isWide = window.size.width > window.size.height
            // The live picture stays the same view when the device turns.
            let layout = isWide ? AnyLayout(HStackLayout(spacing: 8)) : AnyLayout(VStackLayout(spacing: 0))
            layout {
                CameraHead(model: model, isWide: isWide)
                CameraPicture(model: model, isWide: isWide)
                CameraControls(model: model, isWide: isWide) {
                    isChoosingPhotos = true
                } chooseDocuments: {
                    isChoosingDocuments = true
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .background { Color.black.ignoresSafeArea() }
        .preferredColorScheme(.dark)
        .tint(.accentColor)
        // Behind the lock it neither sees labels nor shows that it is on.
        .task(id: isLocked ? -1 : tries) { if !isLocked { await model.run() } }
        .task {
            for await _ in Observations({ model.end != nil }) {
                if let end = model.end { return done(end) }
            }
        }
        // The person comes back from Settings.
        .onChange(of: scenePhase) { if scenePhase == .active, model.sight == .denied { tries += 1 } }
        .onCameraCaptureEvent(isEnabled: model.canShoot && !isLocked) { if $0.phase == .ended { model.shoot() } }
        .modifier(CameraFeedback(model: model))
        // `current` leaves a photo as it is in the library. The system would turn it into a JPEG otherwise.
        .photosPicker(
            isPresented: $isChoosingPhotos, selection: $photos,
            maxSelectionCount: model.readsLabels ? 1 : max(1, model.room), matching: .images,
            preferredItemEncoding: .current
        )
        .onChange(of: photos) { take() }
        .fileImporter(
            isPresented: $isChoosingDocuments,
            allowedContentTypes: model.purpose == .newItem ? [.pdf, .image] : [.data], allowsMultipleSelection: true
        ) { result in
            switch result {
            case .success(let addresses): model.finish(with: addresses.map(PickedFile.document))
            case .failure: model.tell(.storage)
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("camera")
    }

    private func take() {
        guard let first = photos.first else { return }
        if model.readsLabels {
            model.read { try await first.copy().file }
        } else {
            model.finish(with: photos.map(PickedFile.photo))
        }
        photos = []
    }
}

/// What the person feels.
private struct CameraFeedback: ViewModifier {
    let model: CameraModel

    func body(content: Content) -> some View {
        content
            .sensoryFeedback(.impact, trigger: model.presses)
            .sensoryFeedback(.success, trigger: model.found.value) { $1 != nil }
            .sensoryFeedback(.warning, trigger: model.problem.value) { $1 != nil }
            .sensoryFeedback(.selection, trigger: model.readsLabels)
    }
}

/// Closes the camera, says where to point it, and has the light.
private struct CameraHead: View {
    @State private var asksToLeave = false
    let model: CameraModel
    let isWide: Bool

    var body: some View {
        let layout = isWide ? AnyLayout(VStackLayout()) : AnyLayout(HStackLayout(spacing: 8))
        layout {
            RoundButton(.Common.close, symbol: "xmark") {
                if model.shots.isEmpty, model.underWay == 0 { model.close() } else { asksToLeave = true }
            }
            .disabled(model.isEnding)
            .accessibilityIdentifier("close")
            .confirmationDialog(
                Text(.Camera.discardPhotos(model.shots.count + model.underWay)), isPresented: $asksToLeave,
                titleVisibility: .visible
            ) {
                Button(.Common.delete, role: .destructive, action: model.close).accessibilityIdentifier("discard")
                // The system hides a button with the role to cancel here.
                Button(.Common.cancel) {}
            }
            if isWide {
                Spacer()
            } else {
                // In a wide window it is on the picture. Without a picture there is nothing to point at.
                CameraHint(model: model)
                    .opacity(model.sight.hasPicture ? 1 : 0)
                    .accessibilityHidden(!model.sight.hasPicture)
                    .frame(maxWidth: .infinity)
            }
            if model.sight == .live, model.abilities.hasLight {
                RoundButton(
                    model.isLit ? .Camera.lightOff : .Camera.lightOn,
                    symbol: model.isLit ? "flashlight.on.fill" : "flashlight.off.fill", action: model.switchLight
                )
                .accessibilityIdentifier("light")
            } else {
                Color.clear.frame(width: RoundButton.size, height: RoundButton.size)
            }
        }
        .padding(isWide ? .vertical : .horizontal, 12)
        .padding(isWide ? .leading : .vertical, 4)
    }
}

struct CameraHint: View {
    let model: CameraModel

    var body: some View {
        Text(text)
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(.white)
            .multilineTextAlignment(.center)
            .shadow(color: .black, radius: 4)
            .dynamicTypeSize(...DynamicTypeSize.accessibility2)
            .minimumScaleFactor(0.7)
            .accessibilityIdentifier("camera-hint")
    }

    private var text: LocalizedStringResource {
        if model.readsLabels { return .Camera.cameraLabelHint }
        return model.purpose == .newItem ? .Camera.cameraItemHint : .Camera.cameraPhotoHint
    }
}

/// A button on the picture or on the black around it.
struct RoundButton: View {
    static let size: CGFloat = 48

    private let title: LocalizedStringResource
    private let symbol: String
    private let action: () -> Void

    init(_ title: LocalizedStringResource, symbol: String, action: @escaping () -> Void) {
        self.title = title
        self.symbol = symbol
        self.action = action
    }

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 18, weight: .semibold))
                .foregroundStyle(.white)
                .frame(width: Self.size, height: Self.size)
                .contentShape(.circle)
        }
        .buttonStyle(.plain)
        .glassEffect(.regular.interactive(), in: .circle)
        .accessibilityLabel(Text(title))
        .accessibilityShowsLargeContentViewer { Label { Text(title) } icon: { Image(systemName: symbol) } }
    }
}
