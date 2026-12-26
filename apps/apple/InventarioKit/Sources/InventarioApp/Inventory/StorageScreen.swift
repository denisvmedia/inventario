import InventarioCore
import SwiftUI

/// How much room the files of the inventory take.
struct StorageScreen: View {
    @State private var loader: PageLoader<StorageUse>
    private let workspace: Workspace

    init(_ workspace: Workspace) {
        self.workspace = workspace
        _loader = State(initialValue: PageLoader { [connection = workspace.connection] in
            try await connection.storageUse(of: workspace.inventory)
        })
    }

    var body: some View {
        AccountPage(title: .Inventory.storage, workspace: workspace, loader: loader) { use in
            Section {
                VStack(alignment: .leading, spacing: 8) {
                    Text(verbatim: use.used.size).font(.largeTitle.bold())
                    if let share = use.share, let quota = use.quota {
                        ProgressView(value: share).tint(Color.accentColor).accessibilityHidden(true)
                        Text(.Inventory.storageOf(quota.size)).font(.note).foregroundStyle(.brandMuted)
                    }
                }
                .padding(.vertical, 8)
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier("storage-used")
            }
            Section {
                ForEach(StorageUse.Part.allCases, id: \.self) { StorageRow(part: $0, bytes: use.bytes(of: $0)) }
            }
        }
    }
}

private struct StorageRow: View {
    @Environment(\.dynamicTypeSize) private var typeSize
    let part: StorageUse.Part
    let bytes: Int

    var body: some View {
        let layout = typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8)) : AnyLayout(HStackLayout(spacing: 12))
        layout {
            Label { Text(part.title) } icon: { Image(systemName: part.symbol).foregroundStyle(.tint) }
                .labelStyle(.row)
                .frame(maxWidth: .infinity, alignment: .leading)
            Text(verbatim: bytes.size).foregroundStyle(.brandMuted)
        }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("storage-\(part.rawValue)")
    }
}

extension StorageUse.Part {
    fileprivate var title: LocalizedStringResource {
        switch self {
        case .photos: .Inventory.photos
        case .documents: .Inventory.documents
        case .other: .Inventory.otherFiles
        case .backups: .Settings.webBackups
        case .trash: .Settings.trash
        }
    }

    fileprivate var symbol: String {
        switch self {
        case .photos: "photo"
        case .documents: "doc.text"
        case .other: "paperclip"
        case .backups: "externaldrive"
        case .trash: "trash"
        }
    }
}

extension Int {
    /// A number of bytes, as the person reads it.
    fileprivate var size: String { formatted(.byteCount(style: .file, spellsOutZero: false)) }
}
