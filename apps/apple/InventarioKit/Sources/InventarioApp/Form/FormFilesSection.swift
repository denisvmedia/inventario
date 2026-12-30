import InventarioCore
import SwiftUI

/// The photos and documents of a form: one card while there are none, and a row of pictures after that.
struct FormFilesSection: View {
    @Environment(\.dynamicTypeSize) private var typeSize
    @ScaledMetric(relativeTo: .body) private var scaled: CGFloat = 84
    let model: FormModel
    let attaching: Attaching

    private var side: CGFloat { min(scaled, 132) }

    var body: some View {
        let files = model.form?.files ?? []
        let first = model.draftFiles.count + 1
        Section {
            if files.isEmpty, model.copying.isEmpty, model.draftFiles.isEmpty {
                AttachMenu(attaching: attaching) {
                    let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(spacing: 8))
                        : AnyLayout(HStackLayout(alignment: .firstTextBaseline, spacing: 8))
                    layout {
                        Image(systemName: "photo.badge.plus").accessibilityHidden(true)
                        Text(.Uploads.addPhotosAndDocuments)
                            .fontWeight(.medium)
                            .lineLimit(nil)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 14)
                    .contentShape(.rect)
                }
                .disabled(model.isBusy)
                .listRowBackground(Color.brandSurface)
                .accessibilityIdentifier("add-files")
            } else {
                ScrollView(.horizontal) {
                    HStack(spacing: 10) {
                        adding
                        ForEach(model.draftFiles) { file in
                            tile { PreviewImage(file, size: .tile) }
                                .accessibilityElement()
                                .accessibilityLabel(Text(verbatim: file.title))
                                .accessibilityIdentifier("draft-file")
                        }
                        ForEach(Array(files.enumerated()), id: \.element.id) { index, file in
                            FormFileTile(file: file, position: first + index, side: side, model: model)
                        }
                        ForEach(Array(model.copying.enumerated()), id: \.element) { index, id in
                            tile { ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity) }
                                .overlay(alignment: .topTrailing) {
                                    RemoveButton(position: first + files.count + index) {
                                        model.stopCopying(id)
                                    }
                                }
                        }
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 12)
                }
                .scrollIndicators(.hidden)
                .listRowInsets(EdgeInsets())
                .listRowBackground(Color.brandSurface)
                .accessibilityIdentifier("form-files")
            }
            if let failure = model.fileFailure { ErrorRow(failure.uploadText) }
        }
    }

    private func tile(@ViewBuilder _ content: () -> some View) -> some View {
        content().frame(width: side, height: side).background(.fill.tertiary).clipShape(.rect(cornerRadius: 14))
    }

    private var adding: some View {
        AttachMenu(attaching: attaching) {
            Image(systemName: "plus")
                .font(.title2.weight(.medium))
                .foregroundStyle(.tint)
                .frame(width: side, height: side)
                .background(.fill.quaternary, in: .rect(cornerRadius: 14))
                .contentShape(.rect)
        }
        .disabled(model.isBusy)
        .accessibilityLabel(Text(.Uploads.addPhotosAndDocuments))
        .accessibilityIdentifier("add-files")
    }
}

/// A file that waits for its item.
private struct FormFileTile: View {
    @Environment(\.displayScale) private var scale
    @State private var picture: CGImage?
    let file: FormFile
    let position: Int
    let side: CGFloat
    let model: FormModel

    var body: some View {
        Group {
            if let attachment = file.attachment, attachment.isPhoto {
                PreviewImage(attachment, size: .tile)
            } else if let picture {
                Image(decorative: picture, scale: scale).resizable().scaledToFill()
            } else {
                VStack(spacing: 6) {
                    Image(systemName: file.isPhoto ? "photo" : "doc.text")
                        .font(.system(size: 22))
                        .foregroundStyle(.tint)
                    if !file.isPhoto {
                        Text(verbatim: file.title)
                            .font(.caption2)
                            .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
                            .lineLimit(2)
                            .truncationMode(.middle)
                            .foregroundStyle(.brandMuted)
                    }
                }
                .padding(6)
            }
        }
        .frame(width: side, height: side)
        .background(.fill.tertiary)
        .clipShape(.rect(cornerRadius: 14))
        .accessibilityElement()
        .accessibilityLabel(Text(verbatim: file.title))
        .accessibilityIdentifier("form-file")
        .overlay(alignment: .topTrailing) {
            RemoveButton(position: position, fileName: file.title) {
                withAnimation { model.remove(file) }
            }
            .disabled(model.isBusy)
        }
        .task(id: file.id) {
            guard file.attachment == nil else { return }
            picture = await model.copy.picture(of: file, longerSide: Int(side * scale * 1.4))
        }
    }
}

/// The cross in the corner of a picture.
struct RemoveButton: View {
    var name: LocalizedStringResource = .Form.removeFile
    let position: Int
    var fileName: String?
    let action: () -> Void

    // VoiceOver can list just the buttons. Even two photos called Photo.jpg must be distinguishable.
    private var label: String {
        let numbered = "\(String(localized: name)) \(position)"
        guard let fileName, !fileName.isEmpty else { return numbered }
        return "\(numbered), \(fileName)"
    }

    var body: some View {
        Button(action: action) {
            Image(systemName: "xmark.circle.fill")
                .font(.system(size: 20))
                .symbolRenderingMode(.palette)
                .foregroundStyle(.white, .black.opacity(0.55))
                .frame(width: 44, height: 44)
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text(verbatim: label))
        .accessibilityIdentifier("remove-file")
    }
}
