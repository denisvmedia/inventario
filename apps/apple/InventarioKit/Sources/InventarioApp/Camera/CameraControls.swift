import InventarioCore
import SwiftUI

/// The buttons that add something: the library, files, the shutter, and the way on.
struct CameraControls: View {
    @Environment(\.dynamicTypeSize) private var typeSize
    let model: CameraModel
    let isWide: Bool
    let choosePhotos: () -> Void
    let chooseDocuments: () -> Void

    /// The width in a wide window.
    private static let width: CGFloat = 176

    var body: some View {
        if isWide {
            VStack(spacing: 18) {
                if model.purpose == .newItem { ModeSwitch(model: model) }
                Spacer(minLength: 0)
                next
                if !model.readsLabels { Shutter(model: model) }
                HStack(spacing: 12) { sources }
                Spacer(minLength: 0)
            }
            .frame(width: Self.width)
            .padding(.vertical, 12)
            .padding(.trailing, 4)
        } else {
            VStack(spacing: 14) {
                HStack(spacing: 8) {
                    HStack(spacing: 10) { sources }.frame(maxWidth: .infinity, alignment: .leading)
                    if !model.readsLabels { Shutter(model: model) }
                    next.frame(maxWidth: .infinity, alignment: .trailing)
                }
                .frame(minHeight: Shutter.size)
                if model.purpose == .newItem { ModeSwitch(model: model).frame(maxWidth: 280) }
            }
            .frame(maxWidth: 520)
            .padding(.horizontal, 20)
            .padding(.top, 14)
            .padding(.bottom, 8)
        }
    }

    @ViewBuilder private var sources: some View {
        RoundButton(.Uploads.pickPhoto, symbol: "photo.on.rectangle", action: choosePhotos)
            .disabled(model.isOver || !model.readsLabels && model.room == 0)
            .accessibilityIdentifier("pick-photo")
        if !model.readsLabels {
            RoundButton(.Uploads.pickDocument, symbol: "doc", action: chooseDocuments)
                .disabled(model.isOver)
                .accessibilityIdentifier("pick-document")
        }
    }

    /// How many photos there are, with those that are under way.
    private var count: Int { model.shots.count + model.underWay }

    /// The text has two lines, and the number stays with its noun.
    private var useTitle: String {
        String(localized: .Camera.usePhotos(count))
            .replacing(/([0-9])\s/) { "\($0.output.1)\u{A0}" }
    }

    @ViewBuilder private var next: some View {
        if model.isEnding {
            ProgressView().tint(.white).frame(minWidth: 44, minHeight: 44)
        } else if count > 0 {
            Button { model.finish() } label: {
                Text(verbatim: useTitle)
                    .fontWeight(.semibold)
                    .foregroundStyle(.brandOnAccent)
                    .multilineTextAlignment(.center)
                    .lineLimit(2)
                    // In the usual sizes two lines are enough. The text would shrink before it takes the second one.
                    .minimumScaleFactor(typeSize.isAccessibilitySize ? 0.6 : 1)
            }
            .buttonStyle(.borderedProminent)
            .buttonBorderShape(.roundedRectangle(radius: 18))
            .controlSize(.large)
            .dynamicTypeSize(...DynamicTypeSize.accessibility1)
            .accessibilityLabel(Text(.Camera.usePhotos(count)))
            .accessibilityIdentifier("use-photos")
        } else if model.purpose == .newItem, !model.readsLabels {
            Button { model.goOnByHand() } label: {
                Text(.Shell.byHand)
                    .fontWeight(.semibold)
                    .foregroundStyle(.white)
                    .multilineTextAlignment(.center)
                    .minimumScaleFactor(0.6)
                    .frame(minWidth: 44, minHeight: 44)
                    .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .dynamicTypeSize(...DynamicTypeSize.accessibility2)
            .accessibilityIdentifier("by-hand")
        }
    }
}

/// Between photos and labels. With photos there is no way to the labels, because one would lead away from them.
private struct ModeSwitch: View {
    @Bindable var model: CameraModel

    var body: some View {
        Picker(selection: $model.readsLabels) {
            Text(.Camera.cameraItem).tag(false)
            Text(.Camera.cameraLabel).tag(true)
        } label: {
            Text(.Camera.cameraItem)
        }
        .pickerStyle(.segmented)
        .disabled(!model.canChangeMode)
        .accessibilityIdentifier("camera-mode")
    }
}

private struct Shutter: View {
    static let size: CGFloat = 76

    let model: CameraModel

    var body: some View {
        Button(action: model.shoot) { Circle().fill(.white) }
            .buttonStyle(Pressed())
            .disabled(!model.canShoot)
            .opacity(model.canShoot ? 1 : 0.4)
            .accessibilityLabel(Text(.Camera.takePhoto))
            .accessibilityShowsLargeContentViewer { Label(.Camera.takePhoto, systemImage: "camera") }
            .accessibilityIdentifier("shutter")
    }

    private struct Pressed: ButtonStyle {
        func makeBody(configuration: Configuration) -> some View {
            configuration.label
                .padding(8)
                .scaleEffect(configuration.isPressed ? 0.88 : 1)
                .animation(.snappy(duration: 0.12), value: configuration.isPressed)
                .frame(width: Shutter.size, height: Shutter.size)
                .overlay { Circle().strokeBorder(.white, lineWidth: 4) }
                .contentShape(.circle)
        }
    }
}
