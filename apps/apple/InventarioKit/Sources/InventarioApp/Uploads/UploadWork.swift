import InventarioCore
import SwiftUI

/// Runs the queue as long as the app shows something, and gives it time to end when the app leaves the screen.
struct UploadWork: ViewModifier {
    @Environment(\.scenePhase) private var scenePhase
    let uploads: Uploads

    func body(content: Content) -> some View {
        content
            .task { await uploads.run() }
            .task { for await _ in NetworkWatch().returns() { await uploads.resume() } }
            .onChange(of: scenePhase) {
                switch scenePhase {
                case .active: Task { await uploads.resume() }
                case .background: finishInBackground()
                default: break
                }
            }
    }

    /// The system gives some seconds. What does not arrive in them is tried again when the app is back.
    private func finishInBackground() {
        let time = BackgroundTime()
        Task {
            await uploads.settled()
            time.end()
        }
    }
}

/// Lets an open inventory follow its uploads: the screens load again when files have arrived, and a banner tells that a
/// file is stuck when nothing in sight does.
struct UploadNews: ViewModifier {
    @Environment(Banners.self) private var banners: Banners?
    let uploads: Uploads
    let workspace: Workspace

    func body(content: Content) -> some View {
        content
            .task {
                var known = uploads.arrivals(in: workspace)
                for await count in Observations({ [uploads, workspace] in uploads.arrivals(in: workspace) }) {
                    if count > known { workspace.reload() }
                    known = count
                }
            }
            .task {
                var known: LocalizedStringResource?
                for await stuck in Observations({ [uploads, workspace] in uploads.stuck(in: workspace) }) {
                    if let stuck, stuck.text != known, !uploads.isInSight(stuck.target) { banners?.show(stuck.text) }
                    known = stuck?.text
                }
            }
    }
}

extension Uploads {
    struct Stuck {
        let target: UploadTarget
        let text: LocalizedStringResource
    }

    /// The first file of an inventory that did not arrive.
    func stuck(in workspace: Workspace) -> Stuck? {
        for file in files(in: workspace) {
            guard let text = file.note(offline: .Uploads.uploadOffline) else { continue }
            return Stuck(target: file.target, text: text)
        }
        return nil
    }
}
