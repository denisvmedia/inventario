import InventarioCore
import SwiftUI

/// The page of an item in one column, or in two on a wide page.
struct ItemContent: View {
    @Environment(\.open) private var open
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(Uploads.self) private var uploads: Uploads?
    /// Whether VoiceOver is at the row of the uploads.
    @AccessibilityFocusState private var isAtUploads: Bool
    let model: ItemModel
    let summary: ListedItem
    let workspace: Workspace
    let acts: ItemActs
    let attaching: Attaching
    let care: CareActs
    /// The size of the page with everything that the bars cover.
    let size: CGSize
    let insets: EdgeInsets
    /// Whether the name has moved up behind the navigation bar.
    @Binding var isNameHidden: Bool

    var body: some View {
        let photos = model.photos
        ScrollViewReader { page in
            ScrollView {
                if isWide {
                    HStack(alignment: .top, spacing: 24) {
                        PageColumn { photos.isEmpty ? AnyView(facts) : AnyView(pictures(photos, in: page)) }
                        PageColumn { photos.isEmpty ? AnyView(papers(photos, in: page)) : AnyView(facts) }
                    }
                    .padding(.top, insets.top + 8)
                    .modifier(PageMargins(insets: insets))
                } else {
                    VStack(spacing: 0) {
                        if !photos.isEmpty { strip(photos) }
                        PageColumn {
                            facts
                            papers(photos, in: page)
                        }
                        .padding(.top, photos.isEmpty ? insets.top + 8 : 20)
                        .modifier(PageMargins(insets: insets))
                    }
                }
            }
        }
        .gesture(PullToRefresh())
        .scrollEdgeEffectHidden(!photos.isEmpty && !isWide && !isNameHidden, for: .top)
        .ignoresSafeArea(edges: .top)
        .background(Color.brandBackground, ignoresSafeAreaEdges: .all)
    }

    /// In large text two columns leave no room for words.
    private var isWide: Bool {
        size.width - insets.leading - insets.trailing >= (typeSize.isAccessibilitySize ? 1000 : 700)
    }

    // MARK: - The photos

    private func pictures(_ photos: [ItemPhoto], in page: ScrollViewProxy) -> some View {
        Group {
            strip(photos).clipShape(.rect(cornerRadius: PageCard.corner))
            papers(photos, in: page)
        }
    }

    /// The strip leaves room for the name below it, also on a phone on its side.
    private func strip(_ photos: [ItemPhoto]) -> some View {
        let width = isWide ? (size.width - insets.leading - insets.trailing - 24) / 2 : size.width
        let most = isWide ? size.height - insets.top - insets.bottom - 24 : size.height / 2
        return PhotoStrip(
            photos: photos, name: summary.name,
            current: Binding { workspace.items.photos[model.id] } set: { workspace.items.photos[model.id] = $0 },
            open: show(photos) { .strip($0) }
        )
        .frame(height: max(min(0.86 * width, 400, most), 120))
    }

    /// Opens the viewer with the photos in the order of the strip, and then the documents. Without the files there is
    /// nothing to open yet.
    private func show(_ photos: [ItemPhoto], from source: @escaping (Attachment.ID) -> ViewerSource)
        -> ((Attachment.ID) -> Void)? {
        guard let files = model.files else { return nil }
        let all = photos.compactMap(\.file) + files.filter { !$0.isPicture }
        return { [memory = workspace.items, item = model.id, cover = summary.cover?.fileID] file in
            guard let start = all.firstIndex(where: { $0.id == file }) else { return }
            memory.covers[item] = cover
            memory.sources.current = source(file)
            open(.viewer(files: all, start: start, item: item))
        }
    }

    // MARK: - The sections

    /// The files that are on their way to this item.
    private var files: [Upload] { uploads?.files(for: workspace.target(model.id)) ?? [] }

    /// The row can be behind the bars at the edges of the page, so it goes to the middle.
    private func showUploads(in page: ScrollViewProxy) {
        withAnimation { page.scrollTo(Self.uploads, anchor: .center) }
        isAtUploads = true
    }

    private static let uploads = "uploads"

    /// What the item is.
    @ViewBuilder private var facts: some View {
        ItemHead(summary: summary, item: model.item, workspace: workspace)
            .onGeometryChange(for: Bool.self) { [top = insets.top] in
                $0.frame(in: .scrollView).minY + 34 < top
            } action: {
                isNameHidden = $0
            }
        if let failure = model.failure {
            PageSection { FailureRow(failure) { workspace.reload() } }
        }
        if !files.isEmpty {
            PageSection { UploadsRow(files).accessibilityFocused($isAtUploads) }.id(Self.uploads)
        }
        if summary.isDraft, workspace.canWrite { ReviewSection(acts: acts) }
        CareSummary(
            model: model, status: summary.status, acts: workspace.canWrite ? care : nil, retry: workspace.reload
        )
        WarrantySection(summary: summary, notes: model.item?.warrantyNotes ?? "")
        if let item = model.item {
            let facts = ItemFact.all(of: item, in: workspace)
            if !facts.isEmpty {
                PageSection(.Item.itemFacts) { ForEach(facts) { ItemFactRow(fact: $0) } }
            }
            if !item.notes.isBlank {
                PageSection(.Item.notes) {
                    Text(verbatim: item.notes).pageRow().copies(item.notes).accessibilityIdentifier("notes")
                }
            }
        } else if model.failure == nil {
            PageSection(.Item.itemFacts) { PageRowsSkeleton(count: 4) }
        }
    }

    /// What belongs to the item.
    @ViewBuilder private func papers(_ photos: [ItemPhoto], in page: ScrollViewProxy) -> some View {
        let failures = model.partFailures
        CareSection(model: model, acts: workspace.canWrite ? care : nil)
        ItemFilesSection(
            files: model.files, photos: photos, isLoading: model.isWaitingForFiles, failure: failures.files,
            uploads: files, showUploads: { showUploads(in: page) },
            attaching: workspace.canWrite ? attaching : nil, open: show(photos) { .list($0) },
            retry: workspace.reload
        )
        LinkedDocumentsSection(
            documents: model.documents, failure: failures.documents, acts: workspace.canWrite ? acts : nil,
            retry: workspace.reload
        )
        PageSection {
            Button {
                open(.history(item: model.id))
            } label: {
                HStack(spacing: 14) {
                    Image(systemName: "clock.arrow.circlepath").foregroundStyle(.tint).accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(.Item.history)
                        Text(.Item.historyHint).font(.subheadline).foregroundStyle(.brandMuted)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    Image(systemName: "chevron.forward").font(.footnote.weight(.semibold))
                        .foregroundStyle(.brandMuted).accessibilityHidden(true)
                }
                .pageRow()
            }
            .buttonStyle(PageRowStyle())
            .accessibilityIdentifier("history")
        }
    }
}

/// The space around the sections. The scroll view goes up to the edges, so that a photo can be behind the bar.
private struct PageMargins: ViewModifier {
    let insets: EdgeInsets

    func body(content: Content) -> some View {
        content.padding(.horizontal, BarSize.margin).padding(.bottom, 24)
    }
}
