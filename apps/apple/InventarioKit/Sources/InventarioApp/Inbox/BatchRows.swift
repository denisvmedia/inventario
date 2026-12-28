import InventarioCore
import SwiftUI

/// What a review of scanned files says: how far the server is, which files it could not read, and what it has found.
struct BatchRows: View {
    /// The first row.
    static var start: String { "start" }

    let model: BatchReview
    let canWrite: Bool
    let openDraft: (ItemDraft.ID) -> Void
    let openFiles: () -> Void
    let retry: () -> Void

    var body: some View {
        List {
            Section {
                // One row that is always there, so that there is something to scroll to.
                VStack(spacing: 12) { notices }
                    .frame(maxWidth: .infinity, minHeight: 1)
                    .listRowInsets(EdgeInsets())
                    .listRowBackground(Color.clear)
                    .listRowSeparator(.hidden)
                    .id(Self.start)
            }
            .listSectionSpacing(hasNotices ? 16 : 0)
            if let review = model.review {
                if !review.isProcessing { unread(review) }
                candidates(review)
            } else if model.failure == nil {
                Section { skeleton }
            }
        }
        .environment(\.defaultMinListRowHeight, 1)
    }

    @ViewBuilder private var notices: some View {
        if let failure = model.failure {
            FailureRow(failure, retry: retry)
        } else if let problem = model.problem {
            ErrorText(problem.text).modifier(Card())
        }
        if model.review?.isProcessing == true {
            VStack(spacing: 12) {
                ProgressView().controlSize(.large)
                Text(.Inbox.batchProcessing).multilineTextAlignment(.center)
            }
            .frame(maxWidth: .infinity)
            .padding()
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("processing")
        }
        if model.review?.hasFailedDrafts == true { NoticeRow(.Inbox.batchPartial).modifier(Card()) }
    }

    private var hasNotices: Bool {
        model.failure != nil || model.problem != nil || model.review?.isProcessing == true
            || model.review?.hasFailedDrafts == true
    }

    // MARK: - Files without a result

    @ViewBuilder private func unread(_ review: ScanReview) -> some View {
        if !review.unread.isEmpty {
            Section {
                ForEach(Array(review.unread.enumerated()), id: \.offset) { _, unread in UnreadRow(unread: unread) }
            }
            .listRowBackground(Color.brandSurface)
        }
        if review.candidates.isEmpty {
            if review.unread.isEmpty {
                VStack(spacing: 16) {
                    Image(systemName: "doc.text.magnifyingglass")
                        .font(.largeTitle)
                        .foregroundStyle(.tint)
                        .accessibilityHidden(true)
                    Text(.Inbox.batchNoItems).foregroundStyle(.brandMuted).multilineTextAlignment(.center)
                    Button(.Shell.files, action: openFiles)
                        .buttonStyle(.bordered)
                        .accessibilityIdentifier("open-files")
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 24)
                .listRowBackground(Color.clear)
            } else {
                Section { PageRow(.Shell.files, symbol: AppTab.files.symbol, action: openFiles) }
                    .listRowBackground(Color.brandSurface)
                    .accessibilityIdentifier("open-files")
            }
        }
    }

    // MARK: - What was found

    @ViewBuilder private func candidates(_ review: ScanReview) -> some View {
        if !review.candidates.isEmpty {
            Section {
                ForEach(review.candidates) { candidate in
                    CandidateRow(candidate: candidate, model: model, canWrite: canWrite, openDraft: openDraft)
                }
            } header: {
                if !review.open.isEmpty, !review.isProcessing {
                    Text(.Inbox.batchSharedSelection)
                        .font(.note)
                        .foregroundStyle(.brandMuted)
                        .textCase(nil)
                        .accessibilityIdentifier("shared-choice")
                }
            }
            .listRowBackground(Color.brandSurface)
        }
    }

    private var skeleton: some View {
        VStack(alignment: .leading, spacing: 24) {
            ForEach(0..<4, id: \.self) { _ in Text(verbatim: "Something with a name") }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.vertical, 8)
        .redacted(reason: .placeholder)
        .accessibilityElement(children: .ignore)
        .accessibilityRepresentation { ProgressView() }
        .accessibilityIdentifier("loading")
        .listRowBackground(Color.brandSurface)
    }
}

/// The look of a section with one row.
private struct Card: ViewModifier {
    func body(content: Content) -> some View {
        content
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 16)
            .padding(.vertical, 8)
            .background(Color.brandSurface, in: .rect(cornerRadius: 26))
    }
}

/// Files that the server could not read, and why.
private struct UnreadRow: View {
    let unread: ScanReview.Unread

    var body: some View {
        Label {
            VStack(alignment: .leading, spacing: 2) {
                if !unread.files.isEmpty { Text(verbatim: unread.files.joined(separator: ", ")).lineLimit(4) }
                Text(unread.isWithoutItems ? .Inbox.batchNoItems : .Inbox.batchScanFailed)
                    .font(.note)
                    .foregroundStyle(.brandMuted)
            }
        } icon: {
            Image(systemName: "exclamationmark.triangle").foregroundStyle(.brandDanger)
        }
        .labelStyle(.row)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("unread-files")
    }
}

/// One of the things that were found. A switch says whether it becomes a draft, and a tap opens the draft that it has
/// become. A person who may only look sees the same without the two.
private struct CandidateRow: View {
    let candidate: ScanReview.Candidate
    let model: BatchReview
    let canWrite: Bool
    let openDraft: (ItemDraft.ID) -> Void

    var body: some View {
        if let draft = candidate.draft {
            if canWrite {
                Button { openDraft(draft) } label: {
                    HStack(spacing: 12) {
                        drafted
                        PageArrow()
                    }
                    .contentShape(.rect)
                }
                .accessibilityIdentifier("candidate-draft")
            } else {
                drafted
                    .accessibilityElement(children: .combine)
                    .accessibilityIdentifier("candidate-draft")
            }
        } else if canWrite {
            VStack(alignment: .leading, spacing: 8) {
                Toggle(isOn: Binding { model.isChosen(candidate) } set: { model.choose(candidate, $0) }) { name }
                    .tint(Color.accentColor)
                    // A choice that is made now would come too late.
                    .disabled(model.creation.isBusy)
                    .accessibilityIdentifier("candidate")
                if let refusal = model.switches.refusal, refusal.id == candidate.id {
                    ErrorText(refusal.failure.text)
                }
            }
        } else {
            HStack(spacing: 12) {
                name.frame(maxWidth: .infinity, alignment: .leading)
                if candidate.isChosen { Image(systemName: "checkmark").foregroundStyle(.tint).fontWeight(.semibold) }
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(name)
            .accessibilityAddTraits(candidate.isChosen ? .isSelected : [])
            .accessibilityIdentifier("candidate")
        }
    }

    private var drafted: some View {
        VStack(alignment: .leading, spacing: 2) {
            name
            Text(.Inbox.inboxDraft).font(.note).foregroundStyle(.brandMuted)
        }
        .foregroundStyle(Color.primary)
        .multilineTextAlignment(.leading)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var name: Text {
        candidate.name.isEmpty ? Text(.Inbox.untitledDraft) : Text(verbatim: candidate.name)
    }
}
