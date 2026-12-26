import InventarioCore
import SwiftUI

/// The form for a new record, or the reason why the item cannot get one. The page of an item knows that at once. A list
/// does not, so the form waits for the server there.
struct NewCareSheet: View {
    /// Why there is no form.
    enum Obstacle: Equatable {
        /// The server keeps these records for single pieces.
        case pieces(Int)
        /// The item is lent out or in service already.
        case absence(CareRecord)

        init?(_ kind: CareKind, pieces: Int, records: [CareRecord]) {
            if kind.needsSinglePiece, pieces > 1 {
                self = .pieces(pieces)
            } else if kind.isAbsence, let absence = records.first(where: { $0.kind.isAbsence && $0.isOpen }) {
                self = .absence(absence)
            } else {
                return nil
            }
        }
    }

    private enum Stage {
        case loading
        case failed(Failure)
        case form
        case refused(Obstacle)
    }

    @Environment(\.dismiss) private var dismiss
    @State private var stage: Stage
    @State private var attempt = 0
    let kind: CareKind
    let item: Item.ID
    let workspace: Workspace
    let save: (CareFields) async throws -> Void

    init(
        kind: CareKind, item: Item.ID, pieces: Int?, workspace: Workspace,
        save: @escaping (CareFields) async throws -> Void
    ) {
        self.kind = kind
        self.item = item
        self.workspace = workspace
        self.save = save
        let known = pieces.map { Obstacle(kind, pieces: $0, records: []) }
        let isOpen = !kind.needsSinglePiece
        _stage = State(initialValue: known.map { $0.map(Stage.refused) ?? .form } ?? (isOpen ? .form : .loading))
    }

    var body: some View {
        switch stage {
        case .form:
            CareSheet(kind, currency: workspace.inventory.currency, save: save)
        case .refused(let obstacle):
            page { explanation(obstacle) }.presentationDetents([.medium, .large])
        case .failed(let failure):
            page {
                FailureRow(failure) {
                    stage = .loading
                    attempt += 1
                }
            }
        case .loading:
            page { ProgressLine() }.task(id: attempt) { await load() }
        }
    }

    private func page(@ViewBuilder _ content: () -> some View) -> some View {
        NavigationStack {
            ScrollView { content().padding(.vertical, 24) }
                .scrollBounceBehavior(.basedOnSize)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(Color.brandBackground, ignoresSafeAreaEdges: .all)
                .navigationTitle(Text(kind.addLabel))
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button(role: .close) { dismiss() }.accessibilityIdentifier("close")
                    }
                }
        }
    }

    @ViewBuilder private func explanation(_ obstacle: Obstacle) -> some View {
        switch obstacle {
        case .pieces(let count):
            EmptyState(
                Text(.Care.piecesTitle(count)), symbol: kind.symbol, explanation: Text(.Care.piecesExplanation)
            )
            .accessibilityIdentifier("pieces")
        case .absence(let record):
            EmptyState(
                Text(verbatim: record.heading), symbol: record.kind.symbol,
                explanation: record.detail(on: .today()).map { Text(verbatim: $0.text) }
            )
            .accessibilityIdentifier("absence")
        }
    }

    private func load() async {
        let (connection, inventory) = (workspace.connection, workspace.inventory)
        do {
            async let found = connection.item(item, in: inventory)
            async let records = connection.care(ofItem: item, in: inventory)
            let obstacle = try await Obstacle(kind, pieces: found.count, records: records)
            stage = obstacle.map(Stage.refused) ?? .form
        } catch {
            if !Task.isCancelled { stage = .failed(error as? Failure ?? .unexpected) }
        }
    }
}
