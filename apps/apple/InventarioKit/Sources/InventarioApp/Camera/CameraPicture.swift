import InventarioCore
import SwiftUI

/// The live picture in the shape of a photo, with the photos so far and what there is to say. Without a camera it says
/// why.
struct CameraPicture: View {
    let model: CameraModel
    let isWide: Bool

    var body: some View {
        ZStack {
            switch model.sight {
            case .starting, .live:
                let isUpright = model.isUpright ?? !isWide
                LivePicture(model: model)
                    .aspectRatio(isUpright ? 3 / 4 : 4 / 3, contentMode: .fit)
                    .clipShape(.rect(cornerRadius: 18))
                    .overlay(alignment: .top) {
                        if isWide { CameraHint(model: model).padding(12) }
                    }
                    .overlay(alignment: .bottom) { CameraNotes(model: model) }
            case .denied, .missing:
                NoPicture(isDenied: model.sight == .denied)
                    .overlay(alignment: .bottom) { CameraNotes(model: model) }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

/// A tap focuses, and two fingers zoom.
private struct LivePicture: View {
    /// How much VoiceOver zooms with one swipe.
    private static let step: CGFloat = 1.5

    @State private var focus = Fading<CGPoint>(.milliseconds(900))
    /// The zoom at the start of a pinch.
    @State private var start: CGFloat?
    let model: CameraModel

    var body: some View {
        Preview(device: model.device)
            .overlay {
                Color.black
                    .keyframeAnimator(initialValue: 0.0, trigger: model.presses) { view, darkness in
                        view.opacity(darkness)
                    } keyframes: { _ in
                        LinearKeyframe(0.8, duration: 0.04)
                        LinearKeyframe(0, duration: 0.16)
                    }
            }
            .overlay { if model.sight == .live { AimingFrame(isForLabel: model.readsLabels) } }
            .overlay(alignment: .topLeading) {
                if let place = focus.value { FocusRing().position(place).id("\(place)") }
            }
            .contentShape(.rect)
            .onTapGesture { place in
                guard model.sight == .live else { return }
                focus.show(place)
                model.device.focus(at: place)
            }
            .gesture(
                MagnifyGesture()
                    .onChanged { value in
                        let start = start ?? model.zoom
                        self.start = start
                        model.zoom(to: start * value.magnification)
                    }
                    .onEnded { _ in start = nil }
            )
            .accessibilityElement()
            .accessibilityLabel(Text(model.readsLabels ? .Camera.cameraLabel : .Camera.cameraItem))
            .accessibilityValue(Text(verbatim: "\(zoom)×"))
            .accessibilityAdjustableAction { direction in
                model.zoom(to: direction == .increment ? model.zoom * Self.step : model.zoom / Self.step)
            }
            .accessibilityAddTraits(.isImage)
            .accessibilityIdentifier("live-picture")
    }

    private var zoom: String { Double(model.zoom).formatted(.number.precision(.fractionLength(0...1))) }
}

/// The one UIKit view of the screen.
private struct Preview: UIViewRepresentable {
    let device: any CameraDevice

    func makeUIView(context: Context) -> UIView {
        let view = device.makePreview()
        view.isUserInteractionEnabled = false
        return view
    }

    func updateUIView(_ view: UIView, context: Context) {}
}

/// Why there is no live picture. The buttons for the library and for files keep working.
private struct NoPicture: View {
    @Environment(\.openURL) private var openURL
    let isDenied: Bool

    var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                Image(systemName: isDenied ? "camera.fill" : "video.slash.fill")
                    .font(.system(size: 34))
                    .foregroundStyle(.white.opacity(0.8))
                    .frame(width: 84, height: 84)
                    .background(.white.opacity(0.14), in: .circle)
                    .accessibilityHidden(true)
                Text(isDenied ? .Camera.cameraDenied : Failure.camera.text)
                    .foregroundStyle(.white)
                    .multilineTextAlignment(.center)
                    .accessibilityIdentifier("no-camera")
                if isDenied {
                    // The system asks only once. After that, the switch is in Settings.
                    Button {
                        URL(string: UIApplication.openSettingsURLString).map { openURL($0) }
                    } label: {
                        Text(.Camera.allowCamera).fontWeight(.semibold).foregroundStyle(.brandOnAccent)
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.large)
                    .accessibilityIdentifier("allow-camera")
                }
            }
            .dynamicTypeSize(...DynamicTypeSize.accessibility2)
            .frame(maxWidth: 420)
            .padding(24)
            .frame(maxWidth: .infinity)
        }
        .defaultScrollAnchor(.center, for: .alignment)
        .scrollBounceBehavior(.basedOnSize)
    }
}

/// What is wrong, the offer to open a label, and the photos so far.
private struct CameraNotes: View {
    let model: CameraModel

    var body: some View {
        VStack(spacing: 12) {
            if model.found.value != nil {
                Button(action: model.openFound) {
                    Label(.Camera.openFoundLabel, systemImage: "qrcode")
                        .fontWeight(.semibold)
                        .foregroundStyle(.brandOnAccent)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
                .accessibilityIdentifier("open-found-label")
            }
            if let failure = model.problem.value {
                // White on black, because anything can be behind it.
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Image(systemName: "exclamationmark.circle.fill")
                    Text(failure.text)
                }
                .font(.note.weight(.medium))
                .foregroundStyle(.white)
                .padding(.horizontal, 16)
                .padding(.vertical, 12)
                .background(.black.opacity(0.78), in: .rect(cornerRadius: 20))
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier("error")
            }
            if !model.shots.isEmpty || model.underWay > 0 { ShotRow(model: model) }
        }
        .dynamicTypeSize(...DynamicTypeSize.accessibility2)
        .padding(.horizontal, 12)
        .padding(.bottom, 12)
        .animation(.default, value: model.found.value)
        .animation(.default, value: model.problem.value)
        .animation(.default, value: model.shots)
    }
}

/// The photos so far, the last one always in sight.
private struct ShotRow: View {
    let model: CameraModel

    var body: some View {
        ScrollView(.horizontal) {
            HStack(spacing: 8) {
                ForEach(model.shots) { ShotTile(shot: $0, model: model) }
                ForEach(0..<model.underWay, id: \.self) { _ in
                    ProgressView()
                        .frame(width: ShotTile.side, height: ShotTile.side)
                        .background(.black.opacity(0.4), in: .rect(cornerRadius: 12))
                }
            }
        }
        .scrollIndicators(.hidden)
        .scrollClipDisabled()
        .defaultScrollAnchor(.trailing)
        .defaultScrollAnchor(.center, for: .alignment)
        .fixedSize(horizontal: false, vertical: true)
        .accessibilityIdentifier("shots")
    }
}

private struct ShotTile: View {
    static let side: CGFloat = 64

    @Environment(\.displayScale) private var scale
    @State private var picture: CGImage?
    let shot: CaptureFolder.Shot
    let model: CameraModel

    var body: some View {
        Group {
            if let picture {
                Image(decorative: picture, scale: scale).resizable().scaledToFill()
            } else {
                Color.black.opacity(0.4)
            }
        }
        .frame(width: Self.side, height: Self.side)
        .clipShape(.rect(cornerRadius: 12))
        .overlay { RoundedRectangle(cornerRadius: 12).stroke(.white.opacity(0.6), lineWidth: 1) }
        .accessibilityElement()
        .accessibilityLabel(Text(verbatim: "\(String(localized: .Item.photoFileName)) \(place)"))
        .accessibilityAddTraits(.isImage)
        .accessibilityIdentifier("shot")
        .overlay(alignment: .topTrailing) {
            RemoveButton(name: .Account.removePhoto, position: place) { model.remove(shot) }
                .disabled(model.isOver)
        }
        .task(id: shot) { picture = await model.folder.picture(of: shot, longerSide: Int(Self.side * scale * 1.4)) }
    }

    private var place: Int { (model.shots.firstIndex(of: shot) ?? 0) + 1 }
}
