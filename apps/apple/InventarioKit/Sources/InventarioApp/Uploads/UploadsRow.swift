import InventarioCore
import SwiftUI

/// The files that are on their way from here, or why they are not. It is one row of a `PageSection`.
struct UploadsRow: View {
    @Environment(Uploads.self) private var uploads
    @State private var id = UUID()
    /// The files that go away when the person agrees.
    @State private var unwanted: [Upload]?
    let files: [Upload]

    init(_ files: [Upload]) {
        self.files = files
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if let note {
                failure(note)
            } else {
                HStack(spacing: 14) {
                    // A bar without a value does not move on iOS and looks as if nothing happened.
                    ProgressView().accessibilityHidden(true)
                    Text(files.summary)
                }
            }
        }
        .pageRow()
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("uploads")
        .onChange(of: Set(files.map(\.target)), initial: true) { uploads.row(id, shows: $1) }
        .onDisappear { uploads.row(id, shows: nil) }
        .onChange(of: files.summary, initial: true) { files.summary.announce() }
        .alert(
            Text(.Common.delete), isPresented: Binding { unwanted != nil } set: { _ in unwanted = nil },
            presenting: unwanted
        ) { files in
            Button(.Common.delete, role: .destructive) { uploads.discard(files) }
                .accessibilityIdentifier("confirm-discard")
            Button(.Common.cancel, role: .cancel) {}
        } message: { files in
            Text(.Uploads.discardFiles(files.count))
        }
    }

    private var failed: [Upload] { files.filter { $0.failure != nil } }
    /// The reason of the first failure. The others most often have the same.
    private var note: LocalizedStringResource? { failed.first?.note() }

    @ViewBuilder private func failure(_ note: LocalizedStringResource) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 14) {
            Image(systemName: "arrow.up.circle").foregroundStyle(.tint).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(files.summary)
                Text(note).font(.subheadline).foregroundStyle(.brandMuted)
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("uploads-failed")
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 12) { buttons }
            VStack(alignment: .leading, spacing: 8) { buttons }
        }
    }

    @ViewBuilder private var buttons: some View {
        Button(.Common.retry) { uploads.retry(failed) }
            .buttonStyle(.bordered)
            .accessibilityIdentifier("retry-uploads")
        Button(.Common.delete, role: .destructive) { unwanted = failed }
            .buttonStyle(.bordered)
            .accessibilityIdentifier("discard-uploads")
    }
}

/// Says the same as `UploadsRow` in one line, where files are added out of its sight. `show` leads to it.
struct UploadsLine: View {
    let files: [Upload]
    let show: () -> Void

    var body: some View {
        Button(action: show) {
            HStack(spacing: 14) {
                Image(systemName: "arrow.up.circle").foregroundStyle(.tint).accessibilityHidden(true)
                Text(files.summary).frame(maxWidth: .infinity, alignment: .leading)
            }
            .pageRow()
        }
        .buttonStyle(PageRowStyle())
        .accessibilityIdentifier("uploads-line")
    }
}

extension [Upload] {
    /// How many of the files are on their way, or how many did not arrive.
    fileprivate var summary: LocalizedStringResource {
        let failed = count { $0.failure != nil }
        return failed == 0 ? .Uploads.uploadingFiles(count) : .Uploads.filesNotUploaded(failed)
    }
}
