import InventarioCore
import SwiftUI

/// The things that the server has found on scanned files. The person chooses which of them become drafts.
struct BatchScreen: View {
    /// What the page loads for. It loads again when one of these changes.
    private struct Occasion: Hashable {
        let version: Int
        let tries: Int
        let isAway: Bool
    }

    @Environment(\.open) private var open
    @Environment(\.close) private var close
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.verticalSizeClass) private var height
    @Environment(Banners.self) private var banners: Banners?
    @State private var made = Once<BatchReview>()
    /// How often the person has tried again.
    @State private var tries = 0
    private let workspace: Workspace
    private let makeModel: () -> BatchReview

    init(_ workspace: Workspace, id: String) {
        self.init(workspace) { BatchReview(id, in: workspace) }
    }

    init(_ workspace: Workspace, makeModel: @escaping () -> BatchReview) {
        self.workspace = workspace
        self.makeModel = makeModel
    }

    var body: some View {
        let model = made.value(makeModel)
        let isAway = scenePhase == .background
        Group {
            if model.failure == .missing { GonePage() } else { content(of: model) }
        }
        .navigationTitle(Text(.Inbox.reviewBatch))
        .navigationBarTitleDisplayMode(.inline)
        .task(id: Occasion(version: workspace.version, tries: tries, isAway: isAway)) {
            if !isAway { await model.follow() }
        }
        .tellsRefusals(of: model.switches)
    }

    private func content(of model: BatchReview) -> some View {
        ScrollViewReader { reader in
            BatchRows(model: model, canWrite: workspace.canWrite) {
                open(.draft(id: $0))
            } openFiles: {
                close(for: .files)
            } retry: {
                tries += 1
            }
            .pageList(.Inbox.reviewBatch)
            .refreshable { await model.load() }
            .onChange(of: model.problem) {
                guard let problem = model.problem else { return }
                problem.text.announce()
                // The reason is at the top, and the choice that it is about follows.
                withAnimation { reader.scrollTo(BatchRows.start, anchor: .top) }
            }
        }
        .safeAreaBar(edge: .bottom, spacing: 0) {
            if hasButton(model), !isLow {
                button(model)
                    .frame(maxWidth: 640)
                    .padding(.horizontal, 20)
                    .padding(.vertical, 8)
            }
        }
        // The page has no field. On an iPad, the system can keep the room of a keyboard that is gone, and the button
        // would be above it.
        .ignoresSafeArea(.keyboard)
        .toolbar {
            if hasButton(model), isLow {
                ToolbarItem(placement: .confirmationAction) { button(model).environment(\.isInBar, true) }
            }
        }
    }

    /// Whether a button below the list would leave little room for it.
    private var isLow: Bool { height == .compact }

    private func hasButton(_ model: BatchReview) -> Bool {
        workspace.canWrite && model.review?.open.isEmpty == false
    }

    private func button(_ model: BatchReview) -> some View {
        MainButton(.Inbox.createBatchDrafts, isBusy: model.creation.isBusy) {
            model.createDrafts {
                close(for: .inbox)
            } onFailure: { [banners, close] in
                if close.isDone { banners?.show($0.text) }
            }
        }
        .disabled(!model.hasChoice || model.review?.isProcessing == true)
    }
}
