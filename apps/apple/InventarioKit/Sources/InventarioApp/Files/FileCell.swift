import InventarioCore
import SwiftUI

/// A file in one of the three forms of a list, with everything that a person can do with it: a tap shows the file, its
/// lower line leads to what it belongs to, and the menu has the rest. While somebody selects files, a tap selects it.
struct FileCell: View {
    let file: Attachment
    let kind: ListForm.Kind
    let card: CardSize
    let groups: [[FileAction]]
    let isBusy: Bool
    /// Nil while nobody selects files.
    let isSelected: Bool?
    let sight: ListSight
    let open: () -> Void
    let act: (FileAction) -> Void
    let nearEnd: () -> Void

    var body: some View {
        Group {
            switch kind {
            case .rows: row
            case .cards: wideCard
            case .tiles: tile
            }
        }
        .modifier(HeldFile(file: file, groups: isSelected == nil ? groups : [], act: act))
        .background { SightMark(sight: sight, item: file.id, nearEnd: nearEnd) }
        .onDisappear { sight.leave(file.id) }
        .counted(file.id)
    }

    // MARK: - The forms

    private var tile: some View {
        VStack(alignment: .leading, spacing: 0) {
            Button(action: open) { NamedFilePicture(file: file).padding(.bottom, 2) }
                .buttonStyle(ItemButtonStyle(sight: sight, item: file.id, corner: 14))
                .keyboardRow(open: open)
                .modifier(spoken)
            owner.padding(.horizontal, 4)
        }
        .padding(.bottom, 4)
        .overlay(alignment: .topTrailing) {
            if let isSelected {
                SelectionMark(isSelected: isSelected).padding(8)
            } else if !groups.isEmpty {
                FileMenuButton(file: file, groups: groups, isBusy: isBusy, act: act) {
                    Image(systemName: "ellipsis")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(Color.primary)
                        .frame(width: 28, height: 28)
                        .background(Color.brandSurface.opacity(0.85), in: .circle)
                        // The circle is smaller than what a finger needs.
                        .frame(width: 44, height: 44)
                        .contentShape(.rect)
                }
            }
        }
        .background(isSelected == true ? Color.accentColor.opacity(0.15) : .clear, in: .rect(cornerRadius: 14))
    }

    /// The system selects the rows of a `List`, also the ones that two fingers move over, so the row takes no touch
    /// then.
    private var row: some View {
        HStack(spacing: 14) {
            FileSign(file: file, side: 56, symbol: file.symbol)
                .viewerSource(.list(file.id), corner: 13)
                .allowsHitTesting(false)
            facts
            // It keeps its place. With two fingers on the rows, a `List` measures them before it has the marks, and
            // with another width for the texts some rows would stay too high.
            menu.opacity(isSelected == nil ? 1 : 0).accessibilityHidden(isSelected != nil)
        }
        .padding(.leading, 16)
        .padding(.trailing, 4)
        .padding(.vertical, 8)
        .frame(minHeight: ItemRow.height)
        .background { whole }
        .allowsHitTesting(isSelected == nil)
    }

    private var wideCard: some View {
        HStack(spacing: 0) {
            Group {
                if file.isPhoto {
                    PreviewImage(file, size: .tile)
                } else {
                    Rectangle().fill(.fill.tertiary).overlay {
                        Image(systemName: file.symbol).font(.system(size: 34)).foregroundStyle(.tint)
                    }
                }
            }
            .frame(width: card.photo)
            .viewerSource(.list(file.id))
            .allowsHitTesting(false)
            facts.padding(.leading, 14).padding(.vertical, 10)
            VStack {
                if let isSelected { SelectionMark(isSelected: isSelected).padding(10) } else { menu }
                Spacer(minLength: 0)
            }
        }
        .frame(height: card.height)
        .background { whole }
        .background(isSelected == true ? Color.accentColor.opacity(0.15) : .clear)
        .background(Color.brandSurface)
        .clipShape(.rect(cornerRadius: 18))
    }

    // MARK: - Their parts

    private var facts: some View {
        VStack(alignment: .leading, spacing: 2) {
            Group {
                FileTitle(file.title)
                Text(verbatim: file.details).font(.subheadline).foregroundStyle(.brandMuted)
            }
            .allowsHitTesting(false)
            // The button behind them has their texts.
            .accessibilityHidden(true)
            owner
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// Everything that no other button takes shows the file.
    private var whole: some View {
        Button(action: open) { Color.clear }
            .buttonStyle(ItemButtonStyle(sight: sight, item: file.id))
            .keyboardRow(open: open)
            .modifier(spoken)
    }

    // List exposes the trailing swipe action itself. During selection a file only toggles its mark.
    var spokenActions: [FileAction] {
        guard isSelected == nil, !isBusy else { return [] }
        let actions = groups.flatMap { $0 }
        return kind == .rows ? actions.filter { $0 != .trash } : actions
    }

    private var spoken: SpokenFile {
        SpokenFile(file: file, isSelected: isSelected, actions: spokenActions, act: act)
    }

    @ViewBuilder private var menu: some View {
        if !groups.isEmpty {
            FileMenuButton(file: file, groups: groups, isBusy: isBusy, act: act) {
                Image(systemName: "ellipsis")
                    // It has to stay in its square, also in the largest text. A limit for the text size does nothing in
                    // a menu.
                    .font(.system(size: 17))
                    .foregroundStyle(.brandMuted)
                    .frame(width: 44, height: 44)
                    .contentShape(.rect)
            }
        }
    }

    /// With one owner a tap leads there, and with several the menu names them.
    @ViewBuilder private var owner: some View {
        let owners = file.owners
        if let first = owners.first {
            let line = OwnerLine(owners: owners).padding(.vertical, 3).contentShape(.rect)
            Group {
                if isSelected != nil {
                    line.accessibilityHidden(true)
                } else if owners.count == 1 {
                    Button { act(.open(first)) } label: { line }
                        .accessibilityLabel(Text(.Viewer.openNamed(first.entityName)))
                } else {
                    Menu {
                        FileMenu(file: file, groups: groups, act: act)
                    } label: {
                        line
                    }
                    .menuOrder(.fixed)
                    .accessibilityLabel(Text(verbatim: owners.map(\.entityName).joined(separator: ", ")))
                }
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("file-owner")
        }
    }
}

extension FileCell: nonisolated Equatable {
    /// As for `ItemCell`.
    nonisolated static func == (left: FileCell, right: FileCell) -> Bool {
        left.file == right.file && left.kind == right.kind && left.card == right.card && left.groups == right.groups
            && left.isBusy == right.isBusy && left.isSelected == right.isSelected && left.sight === right.sight
    }
}

/// What VoiceOver says about the button that shows a file.
private struct SpokenFile: ViewModifier {
    let file: Attachment
    let isSelected: Bool?
    let actions: [FileAction]
    let act: (FileAction) -> Void

    func body(content: Content) -> some View {
        content
            .accessibilityLabel(Text(verbatim: "\(file.title), \(file.kindText)"))
            .accessibilityAddTraits(isSelected == true ? .isSelected : [])
            .accessibilityActions {
                let menu = FileMenu(file: file, groups: [actions], act: act)
                ForEach(actions, id: \.self, content: menu.entry)
            }
            .accessibilityIdentifier("file")
    }
}
