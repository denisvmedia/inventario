import InventarioCore
import SwiftUI

/// The camera over the whole window, and then the form with its pictures, or what a label points to. A person who
/// cannot add items has it for labels only.
struct ScanScreen: View {
    @Environment(\.open) private var open
    @Environment(\.close) private var close
    @State private var scan = Once<ItemScan>()
    private let workspace: Workspace
    private let area: String?

    init(_ workspace: Workspace, area: String?) {
        self.workspace = workspace
        self.area = area
    }

    var body: some View {
        let scan = scan.value { ItemScan(in: workspace, area: area) }
        CameraScreen(model: scan.camera) { end in
            switch end {
            case .files(_, let picked): open(.newItem(scan.start(with: picked)))
            case .byHand: open(.newItem(scan.start(with: [])))
            case .label(.item(let id)): open(.item(id: id))
            case .label(.area(let id)): open(.place(.area, id: id))
            case .closed: close()
            }
        }
        .toolbarVisibility(.hidden, for: .navigationBar)
    }
}

/// The camera for a new item. The form exists on the device from the first photo on. So when the app ends while the
/// camera is open, the form comes back and finds its photos.
final class ItemScan {
    let camera: CameraModel
    private let form: ItemForm.Subject
    private let id = UUID()
    private let area: String?

    /// `store` and `captures` are for tests.
    init(
        in workspace: Workspace, area: String?, device: any CameraDevice = DeviceCamera.make(),
        store: FormStore? = nil, captures: CaptureStore? = nil
    ) {
        self.area = area
        let form = ItemForm(new: id, area: area, currency: workspace.inventory.currency)
        self.form = form.subject
        let forms = store ?? .ofThisApp(workspace)
        var copy: FormCopy?
        camera = CameraModel(
            workspace.canWrite ? .newItem : .label, limit: ScanLimit.files, device: device,
            folder: (captures ?? .ofThisApp(workspace)).folder(for: form.subject), label: workspace.target(ofLabel:)
        ) { hasPhotos in
            if hasPhotos {
                copy = forms.copy(of: form.subject, in: workspace.inventory.id)
                copy?.keep(form, FormView())
            } else {
                copy?.remove()
            }
        }
    }

    /// The form finds the photos by its id.
    func start(with picked: [PickedFile]) -> NewItem {
        NewItem(id: id, area: area, files: Handover(picked))
    }
}

extension CaptureStore {
    /// The photos of the signed-in person. An operator who acts as somebody else leaves nothing behind.
    static func ofThisApp(_ workspace: Workspace) -> CaptureStore {
        workspace.active.isBorrowed
            ? CaptureStore(borrowedIn: borrowed) : CaptureStore(.ofThisApp, of: workspace.owner)
    }

    private static let borrowed = TemporaryFile.picked.url()
}

extension Workspace {
    /// What a code points to. Nil for everything but a label of this inventory on this server.
    func target(ofLabel text: String) -> ItemLabel.Target? {
        guard let label = connection.endpoint.label(text), label.inventory == inventory.slug else { return nil }
        return label.target
    }
}
