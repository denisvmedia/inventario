import InventarioCore
import PDFKit
import SwiftUI

/// The preview, Share and Print must all use the same edition. A canceled build owns its own folder
/// until it stops writing, even when the person immediately goes back or chooses another sheet.
struct PaperScreen<Edition: Equatable, Options: View>: View {
    private struct Preview {
        let edition: Edition
        let file: URL
        let document: PDFDocument

        func remove() { try? FileManager.default.removeItem(at: file.deletingLastPathComponent()) }
    }

    @State private var preview: Preview?
    @State private var failure: LocalizedStringResource?
    @State private var retry = 0
    @State private var anchor = PrintAnchor()
    let title: LocalizedStringResource
    let name: LocalizedStringResource
    let edition: Edition
    let previewID: String
    @ViewBuilder let options: () -> Options
    let build: (URL) async throws -> Void

    var body: some View {
        VStack(spacing: 0) {
            options().padding(.horizontal).padding(.vertical, 8)
            Divider()
            if let failure {
                FailureRow(failure) { retry += 1 }.padding()
            }
            if let preview, preview.edition == edition {
                PaperPage(
                    document: preview.document, title: String(localized: name),
                    covered: EdgeInsets(), previewID: previewID
                )
                .id(preview.file)
            } else if failure == nil {
                ProgressView().frame(maxHeight: .infinity)
            }
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity)
        .pageBackground()
        .navigationTitle(Text(title))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if let preview, preview.edition == edition {
                ToolbarItem(placement: .topBarTrailing) {
                    ShareLink(item: preview.file) { Label(.Paper.share, systemImage: "square.and.arrow.up") }
                        .accessibilityIdentifier("paper-share")
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button(.Paper.print, systemImage: "printer") {
                        anchor.present(preview.file) { failure = Failure.storage.text }
                    }
                    .background { PrintSource(anchor: anchor) }
                    .accessibilityIdentifier("paper-print")
                }
            }
        }
        .task(id: Build(edition: edition, retry: retry)) { await prepare() }
        .onDisappear {
            preview?.remove()
            preview = nil
        }
    }

    private struct Build: Equatable {
        let edition: Edition
        let retry: Int
    }

    private func prepare() async {
        preview?.remove()
        preview = nil
        failure = nil
        let folder = URL.temporaryDirectory.appending(path: UUID().uuidString, directoryHint: .isDirectory)
        let file = folder.appending(path: String(localized: name) + ".pdf")
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            try await build(file)
            try Task.checkCancellation()
            guard let document = PDFDocument(url: file), document.pageCount > 0 else { throw Failure.unexpected }
            preview = Preview(edition: edition, file: file, document: document)
        } catch {
            try? FileManager.default.removeItem(at: folder)
            guard !Task.isCancelled else { return }
            if error is NoAreas {
                failure = .Places.noAreas
            } else if error is ReportLimitExceeded {
                failure = .Paper.reportTooMany
            } else {
                failure = (error as? Failure ?? .storage).text
            }
        }
    }
}

/// On an iPad the printer picker needs the frame of the button in the current window.
private final class PrintAnchor {
    weak var view: UIView?

    func present(_ url: URL, failed: @escaping () -> Void) {
        guard let view else { return failed() }
        let controller = UIPrintInteractionController.shared
        let info = UIPrintInfo(dictionary: nil)
        info.jobName = url.lastPathComponent
        info.outputType = .general
        controller.printInfo = info
        controller.printingItem = url
        let shown = controller.present(from: view.bounds, in: view, animated: true) { printer, _, error in
            printer.printingItem = nil
            if error != nil { failed() }
        }
        if !shown {
            controller.printingItem = nil
            failed()
        }
    }
}

private struct PrintSource: UIViewRepresentable {
    let anchor: PrintAnchor

    func makeUIView(context: Context) -> UIView { UIView() }
    func updateUIView(_ view: UIView, context: Context) { anchor.view = view }
}
