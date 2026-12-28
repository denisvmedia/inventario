import InventarioCore
import SwiftUI

/// The tags that several records get, and those that they lose. All other tags of a record stay.
struct TagChanges: Equatable {
    /// Slugs, and the texts of new tags.
    private(set) var added: [String] = []
    private(set) var removed: [String] = []

    var isEmpty: Bool { added.isEmpty && removed.isEmpty }

    /// Goes from no change to a tag that is added, to one that is taken away, and back.
    mutating func toggle(_ tag: String) {
        if let index = added.firstIndex(of: tag) {
            added.remove(at: index)
            removed.append(tag)
        } else if let index = removed.firstIndex(of: tag) {
            removed.remove(at: index)
        } else {
            added.append(tag)
        }
    }

    mutating func add(_ tag: String) {
        removed.removeAll { $0 == tag }
        if !added.contains(tag) { added.append(tag) }
    }
}

/// Changes the tags of all selected records.
struct TagChangeSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var changes = TagChanges()
    @State private var typed = ""
    /// Such as "3 files".
    let count: LocalizedStringResource
    let tags: [ItemTag]
    let isBusy: Bool
    /// Why the last try did not work.
    let failure: Failure?
    let apply: (TagChanges) -> Void

    var body: some View {
        NavigationStack {
            TagPage(
                typed: $typed, tags: tags, first: new, chosen: Set(changes.added), removed: Set(changes.removed)
            ) {
                changes.toggle($0)
            } add: {
                changes.add($0)
            } head: {
                if let failure { ErrorText(failure.text) }
                VStack(alignment: .leading, spacing: 2) {
                    Text(count).foregroundStyle(Color.primary)
                    Text(.Bulk.tagStatesHint).font(.note).foregroundStyle(.brandMuted)
                }
                .accessibilityElement(children: .combine)
            }
            .disabled(isBusy)
            .navigationTitle(Text(.Bulk.changeTags))
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(role: .close) { dismiss() }.disabled(isBusy).accessibilityIdentifier("close-choice")
                }
                ToolbarItem(placement: .confirmationAction) {
                    if isBusy {
                        ProgressView()
                    } else {
                        Button(.Items.applyFilters, action: finish)
                            .disabled(changes.isEmpty && typed.isBlank)
                            .accessibilityIdentifier("apply-tags")
                    }
                }
            }
        }
        .interactiveDismissDisabled(isBusy || !changes.isEmpty)
        .presentationDetents(typeSize.isAccessibilitySize ? [.large] : [.medium, .large])
    }

    /// The tags that the server does not have yet.
    private var new: [String] {
        (changes.added + changes.removed).filter { tag in !tags.contains { $0.slug == tag } }
    }

    private func finish() {
        // What was typed belongs to the choice.
        if let tag = tags.tag(typed: typed, among: changes.added) { changes.add(tag) }
        typed = ""
        apply(changes)
    }
}
