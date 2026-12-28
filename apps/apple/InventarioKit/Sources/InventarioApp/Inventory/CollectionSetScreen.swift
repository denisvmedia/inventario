import InventarioCore
import SwiftUI

/// The ready-made item types and custom fields for collections.
struct CollectionSetScreen: View {
    @Environment(Banners.self) private var banners: Banners?
    @State private var loader: PageLoader<CollectionSet>
    @State private var submission = Submission()
    @State private var question: Question?
    private let workspace: Workspace

    init(_ workspace: Workspace) {
        self.workspace = workspace
        _loader = State(initialValue: PageLoader { [connection = workspace.connection] in
            try await connection.collectionSet(of: workspace.inventory)
        })
    }

    var body: some View {
        AccountPage(title: .Shell.collectionSet, workspace: workspace, loader: loader) { set in
            Section {
                Text(.Inventory.collectionSetIntro)
                if workspace.canManagePlaces, !set.isComplete { add }
            }
            Section {
                rows(set.types, taken: .Inventory.collectionTakenType)
            } header: { SectionName(.Settings.webItemTypes) }
            Section {
                rows(set.fields, taken: .Inventory.collectionTakenField)
            } header: { SectionName(.Settings.webCustomFields) }
            if workspace.canManagePlaces, set.types.contains(where: \.isUnused) {
                Section {
                    Button(.Inventory.collectionRemove, role: .destructive) { question = removal(from: set) }
                        .accessibilityIdentifier("remove-set")
                }
            }
        }
        .disabled(submission.isBusy)
        .asks($question, with: submission)
    }

    private var add: some View {
        Button {
            submission.run {
                try await workspace.connection.addCollectionSet(to: workspace.inventory)
            } onSuccess: {
                changed($0)
            }
        } label: {
            HStack {
                Text(.Inventory.collectionAdd).frame(maxWidth: .infinity, alignment: .leading)
                if submission.isBusy { ProgressView() }
            }
        }
        .accessibilityIdentifier("add-set")
    }

    private func rows(_ entries: [CollectionSet.Entry], taken: LocalizedStringResource) -> some View {
        ForEach(entries) { entry in
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(verbatim: entry.name)
                    if entry.isTaken { Text(taken).font(.subheadline).foregroundStyle(.brandMuted) }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                if entry.isPresent {
                    Image(systemName: "checkmark")
                        .fontWeight(.semibold)
                        .foregroundStyle(.tint)
                        .accessibilityLabel(Text(.Inventory.collectionPresent))
                }
            }
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("entry-\(entry.id)")
        }
    }

    /// The server deletes nothing that is not in the question.
    private func removal(from set: CollectionSet) -> Question {
        let names = (set.types + set.fields).filter(\.isUnused).map(\.name)
        return Question(
            title: .Inventory.collectionRemove,
            text: String(localized: .Inventory.collectionRemoveConfirmation(names.formatted())),
            button: .Common.delete
        ) {
            let result = try await workspace.connection.removeUnused(of: set, from: workspace.inventory)
            changed(result)
            banners?.show(result.kept.isEmpty ? .Files.deleted : .Inventory.collectionKept(result.kept.formatted()))
        }
    }

    /// The other pages have lists of the types and the fields.
    private func changed(_ set: CollectionSet) {
        loader.take(set)
        workspace.reload()
    }
}
